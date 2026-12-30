#include "disc_check.h"

#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#include <cctype>
#include <cstdarg>
#include <cstdio>
#include <cstring>
#include <optional>
#include <string_view>
#include <unordered_set>
#include <vector>

#if defined(__APPLE__)
#include <CommonCrypto/CommonDigest.h>
#else
#include <openssl/sha.h>
#endif

// The image is an Xbox 360 game disc file system ("GDFX"); the executable is an XEX2 file. Both
// formats are described in ReXGlue (src/filesystem/gdfx.cpp, rex/kernel/types/xex.h), in Xenia
// and on the Free60 wiki. The file is untrusted, can be cut off anywhere and can still be growing
// while it is copied to the phone, so every place is checked against the file's size first.

namespace disc_check {
namespace {

// The one disc this app's code was translated from.
constexpr uint32_t kTitleID = 0x4D5307F2;
constexpr uint32_t kMediaID = 0x690B3287;
constexpr char kExecutableSHA256[] =
    "e9c50a67db15aa59d4887f819e103db0718f1392f5577e01547c5711d92f18d5";

constexpr uint64_t kSector = 2048;
constexpr uint64_t kPartitionStarts[] = {0, 0xFB20, 0x20600, 0x2080000, 0xFD90000};
constexpr char kVolumeMagic[] = "MICROSOFT*XBOX*MEDIA";
constexpr size_t kMagicLength = sizeof(kVolumeMagic) - 1;
constexpr uint64_t kLargestTable = 32u << 20;
constexpr uint64_t kLargestExecutable = 256u << 20;
constexpr size_t kEntryHead = 14;  // two children, sector, size, attributes, name length
constexpr uint8_t kIsFolder = 0x10;
constexpr size_t kXexFixedHeader = 24;
constexpr uint32_t kXexExecutionInfo = 0x00040006;

uint32_t Little16(const uint8_t* at) { return at[0] | at[1] << 8; }
uint32_t Little32(const uint8_t* at) { return Little16(at) | Little16(at + 2) << 16; }
uint32_t Big32(const uint8_t* at) {
  return uint32_t(at[0]) << 24 | at[1] << 16 | at[2] << 8 | at[3];
}

class File {
 public:
  explicit File(const std::string& path) : fd_(open(path.c_str(), O_RDONLY | O_CLOEXEC)) {
    struct stat info;
    if (fd_ >= 0 && fstat(fd_, &info) == 0 && info.st_size > 0) {
      size_ = uint64_t(info.st_size);
    }
  }
  ~File() {
    if (fd_ >= 0) {
      close(fd_);
    }
  }
  File(const File&) = delete;
  File& operator=(const File&) = delete;

  bool IsOpen() const { return fd_ >= 0; }
  uint64_t Size() const { return size_; }

  // Whether `length` bytes at `offset` are inside the file. Written so that nothing can overflow.
  bool Holds(uint64_t offset, uint64_t length) const {
    return offset <= size_ && length <= size_ - offset;
  }

  bool Read(uint64_t offset, uint8_t* to, size_t length) const {
    if (!Holds(offset, length)) {
      return false;
    }
    while (length > 0) {
      const ssize_t got = pread(fd_, to, length, off_t(offset));
      if (got <= 0) {
        return false;
      }
      to += got;
      offset += uint64_t(got);
      length -= size_t(got);
    }
    return true;
  }

 private:
  int fd_;
  uint64_t size_ = 0;
};

struct Entry {
  std::string name;
  uint64_t sector = 0;
  uint64_t size = 0;
  bool is_folder = false;
};

// The entries of one directory table. The table is a search tree whose links are positions in
// units of four bytes. Each position is taken once, so a tree with a loop still ends.
// Nothing when the table is damaged.
std::optional<std::vector<Entry>> Entries(const std::vector<uint8_t>& table) {
  std::vector<Entry> entries;
  if (table.size() < kEntryHead || Little32(table.data()) == 0xFFFFFFFF) {
    return entries;  // an empty directory is filled with FF
  }
  std::unordered_set<uint32_t> taken;
  std::vector<uint32_t> waiting{0};
  while (!waiting.empty()) {
    const uint32_t position = waiting.back();
    waiting.pop_back();
    if (!taken.insert(position).second) {
      continue;
    }
    const size_t at = size_t(position) * 4;
    if (at + kEntryHead > table.size()) {
      return std::nullopt;
    }
    const uint8_t* raw = table.data() + at;
    const size_t name_length = raw[13];
    if (name_length > table.size() - at - kEntryHead) {
      return std::nullopt;
    }
    Entry entry;
    entry.name.assign(reinterpret_cast<const char*>(raw) + kEntryHead, name_length);
    entry.sector = Little32(raw + 4);
    entry.size = Little32(raw + 8);
    entry.is_folder = raw[12] & kIsFolder;
    entries.push_back(std::move(entry));
    for (const uint32_t child : {Little16(raw), Little16(raw + 2)}) {
      if (child != 0) {
        waiting.push_back(child);
      }
    }
  }
  return entries;
}

bool SameName(std::string_view a, std::string_view b) {
  if (a.size() != b.size()) {
    return false;
  }
  for (size_t i = 0; i < a.size(); ++i) {
    if (std::tolower(static_cast<unsigned char>(a[i])) !=
        std::tolower(static_cast<unsigned char>(b[i]))) {
      return false;
    }
  }
  return true;
}

class Disc {
 public:
  Disc(const File& file, uint64_t start) : file_(file), start_(start) {}

  // Whether the data of an entry lies inside the file.
  bool Holds(const Entry& entry) const {
    return entry.sector <= (file_.Size() - start_) / kSector &&
           file_.Holds(start_ + entry.sector * kSector, entry.size);
  }

  bool Read(const Entry& entry, std::vector<uint8_t>& to) const {
    if (!Holds(entry)) {
      return false;
    }
    to.resize(size_t(entry.size));
    return file_.Read(start_ + entry.sector * kSector, to.data(), to.size());
  }

  std::optional<std::vector<Entry>> ReadFolder(const Entry& folder) const {
    std::vector<uint8_t> table;
    if (folder.size > kLargestTable || !Read(folder, table)) {
      return std::nullopt;
    }
    return Entries(table);
  }

  // Walks every folder below `top`. False when a file ends beyond the image or a folder cannot be
  // read. Only folders are read.
  bool IsComplete(const std::vector<Entry>& top) const {
    std::unordered_set<uint64_t> visited;
    std::vector<Entry> folders;
    const auto take = [&](const std::vector<Entry>& entries) {
      for (const Entry& entry : entries) {
        if (!Holds(entry)) {
          return false;
        }
        if (entry.is_folder && entry.size > 0 && visited.insert(entry.sector).second) {
          folders.push_back(entry);
        }
      }
      return true;
    };
    if (!take(top)) {
      return false;
    }
    while (!folders.empty()) {
      const Entry folder = std::move(folders.back());
      folders.pop_back();
      const auto entries = ReadFolder(folder);
      if (!entries || !take(*entries)) {
        return false;
      }
    }
    return true;
  }

 private:
  const File& file_;
  uint64_t start_;
};

struct Identity {
  uint32_t title = 0;
  uint32_t media = 0;
};

std::optional<Identity> ReadIdentity(const std::vector<uint8_t>& xex) {
  if (xex.size() < kXexFixedHeader || std::memcmp(xex.data(), "XEX2", 4) != 0) {
    return std::nullopt;
  }
  const uint64_t count = Big32(xex.data() + 20);
  if (count > (xex.size() - kXexFixedHeader) / 8) {
    return std::nullopt;
  }
  for (uint64_t i = 0; i < count; ++i) {
    const uint8_t* pair = xex.data() + kXexFixedHeader + i * 8;
    if (Big32(pair) != kXexExecutionInfo) {
      continue;
    }
    const uint64_t at = Big32(pair + 4);
    if (at > xex.size() || xex.size() - at < 24) {
      return std::nullopt;
    }
    return Identity{.title = Big32(xex.data() + at + 12), .media = Big32(xex.data() + at)};
  }
  return std::nullopt;
}

std::string HexSHA256(const std::vector<uint8_t>& data) {
  uint8_t digest[32];
#if defined(__APPLE__)
  CC_SHA256(data.data(), CC_LONG(data.size()), digest);
#else
  SHA256(data.data(), data.size(), digest);
#endif
  std::string text;
  for (const uint8_t byte : digest) {
    char pair[3];
    std::snprintf(pair, sizeof(pair), "%02x", byte);
    text += pair;
  }
  return text;
}

__attribute__((format(printf, 1, 2))) std::string Text(const char* format, ...) {
  char line[512];
  va_list values;
  va_start(values, format);
  std::vsnprintf(line, sizeof(line), format, values);
  va_end(values);
  return line;
}

}  // namespace

Report Check(const std::string& path) {
  const File file(path);
  if (!file.IsOpen()) {
    return {Result::kUnreadable, "the file cannot be opened"};
  }
  const unsigned long long bytes = file.Size();

  std::optional<uint64_t> start;
  uint8_t volume[kMagicLength + 8];
  for (const uint64_t candidate : kPartitionStarts) {
    if (file.Read(candidate + 32 * kSector, volume, sizeof(volume)) &&
        std::memcmp(volume, kVolumeMagic, kMagicLength) == 0) {
      start = candidate;
      break;
    }
  }
  if (!start) {
    return {Result::kNotADisc, Text("no game partition in %llu bytes", bytes)};
  }
  const Disc disc(file, *start);

  Entry root;
  root.sector = Little32(volume + kMagicLength);
  root.size = Little32(volume + kMagicLength + 4);
  root.is_folder = true;
  const auto top = disc.ReadFolder(root);
  if (!top) {
    return {Result::kIncomplete,
            Text("root directory (sector %llu, %llu bytes) is not in the %llu bytes of the image",
                 static_cast<unsigned long long>(root.sector),
                 static_cast<unsigned long long>(root.size), bytes)};
  }

  const Entry* executable = nullptr;
  for (const Entry& entry : *top) {
    if (!entry.is_folder && SameName(entry.name, "default.xex")) {
      executable = &entry;
      break;
    }
  }
  if (!executable) {
    return {Result::kNotADisc, Text("no default.xex among %zu root entries", top->size())};
  }
  const unsigned long long xex_bytes = executable->size;
  if (!disc.Holds(*executable)) {
    return {Result::kIncomplete,
            Text("default.xex (%llu bytes) ends beyond the %llu bytes of the image", xex_bytes,
                 bytes)};
  }
  if (executable->size < kXexFixedHeader || executable->size > kLargestExecutable) {
    return {Result::kNotADisc, Text("default.xex has an impossible size, %llu bytes", xex_bytes)};
  }
  std::vector<uint8_t> xex;
  if (!disc.Read(*executable, xex)) {
    return {Result::kUnreadable, Text("default.xex (%llu bytes) cannot be read", xex_bytes)};
  }

  const std::optional<Identity> identity = ReadIdentity(xex);
  const std::string sha256 = HexSHA256(xex);
  const std::string found =
      identity ? Text("title %08X, media %08X, default.xex %s", identity->title, identity->media,
                      sha256.c_str())
               : Text("no title ID, default.xex %s", sha256.c_str());
  if (sha256 != kExecutableSHA256) {
    if (!identity) {
      return {Result::kIncomplete, found};
    }
    return {identity->title == kTitleID ? Result::kOtherEdition : Result::kOtherGame, found};
  }
  if (!identity || identity->title != kTitleID || identity->media != kMediaID) {
    return {Result::kOtherEdition, found};
  }
  if (!disc.IsComplete(*top)) {
    return {Result::kIncomplete, found + Text(", but files end beyond the %llu bytes", bytes)};
  }
  return {Result::kOk, found + Text(", image %llu bytes", bytes)};
}

}  // namespace disc_check
