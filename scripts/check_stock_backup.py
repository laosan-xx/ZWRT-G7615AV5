#!/usr/bin/env python3
"""Check a local G7615AV5 backup. Never contact a device or print backup contents."""

import argparse
import hashlib
import os
import re
import stat
import struct
import sys
from pathlib import Path

if __name__ == "__main__":
    sys.dont_write_bytecode = True

from restore_stock_bootweb import CheckError, Partition, SIZES


class Parser(argparse.ArgumentParser):
    def error(self, message):
        # argparse would otherwise echo arguments such as the backup directory.
        self.print_usage(sys.stderr)
        self.exit(2, "参数错误。请用 --backup-dir 指定一个本地备份目录。\n")


def is_link(st):
    return stat.S_ISLNK(st.st_mode) or bool(
        getattr(st, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT
    )


def local_directory(raw):
    if raw.startswith(("\\\\", "//")):
        raise OSError
    directory = Path(os.path.abspath(raw))
    if os.name == "nt":
        import ctypes

        if not re.fullmatch(r"[A-Za-z]:", directory.drive):
            raise OSError
        # Removable, fixed, optical or RAM disk. Reject network and device paths.
        if ctypes.windll.kernel32.GetDriveTypeW(directory.anchor) not in (2, 3, 5, 6):
            raise OSError
    for path in (*reversed(directory.parents), directory):
        info = path.lstat()
        if is_link(info) or not stat.S_ISDIR(info.st_mode):
            raise OSError
    return directory


def regular(path):
    st = path.lstat()
    if is_link(st) or not stat.S_ISREG(st.st_mode) or st.st_nlink != 1:
        raise OSError
    return st


def read_file(path, st):
    # Bound the read even if the file grows while it is being checked.
    flags = os.O_RDONLY | getattr(os, "O_BINARY", 0) | getattr(os, "O_NOFOLLOW", 0)
    with os.fdopen(os.open(path, flags), "rb") as stream:
        if not os.path.samestat(st, os.fstat(stream.fileno())):
            raise OSError
        data = stream.read(st.st_size + 1)
    current = regular(path)
    if (not os.path.samestat(st, current) or len(data) != st.st_size
            or st.st_size != current.st_size or st.st_mtime_ns != current.st_mtime_ns):
        raise OSError
    return data


def read_manifest(directory):
    path = directory / "SHA256SUMS.txt"
    try:
        st = regular(path)
    except FileNotFoundError:
        return {}, "清单缺失"
    except OSError:
        return {}, "清单不可读"
    if not 0 < st.st_size <= 64 * 1024:
        return {}, "格式异常"
    try:
        lines = read_file(path, st).decode("utf-8-sig").splitlines()
    except UnicodeError:
        return {}, "格式异常"
    except OSError:
        return {}, "清单不可读"

    expected = {}
    seen = set()
    for line in lines:
        match = re.fullmatch(r"([a-fA-F0-9]{64}) [ *](mtd[0-9]+_[a-zA-Z0-9._-]+\.bin)", line)
        if not match or match[2].lower() in seen:
            return {}, "格式异常"
        seen.add(match[2].lower())
        expected[match[2]] = match[1].lower()
    return (expected, "") if expected else ({}, "格式异常")


def inspect(name, files, expected, issue):
    matches = [p for p in files if re.fullmatch(rf"mtd[0-9]+_{name}\.bin", p.name, re.ASCII | re.I)]
    if len(matches) != 1:
        return "-", "未检查", "缺少文件" if not matches else "文件不唯一"
    path = matches[0]
    # The stock restore tool looks up exact names even on case-insensitive filesystems.
    if path.name != path.name.lower():
        return "-", "未检查", "文件名不符合"
    try:
        st = regular(path)
        if not 0 < st.st_size <= SIZES[name]:
            return st.st_size, "未检查", "大小异常"
        data = read_file(path, st)
    except OSError:
        return "-", "未检查", "文件不可读或为链接"

    digest = expected.get(path.name)
    checksum = issue or "缺少该项"
    if digest:
        checksum = "一致" if hashlib.sha256(data).hexdigest() == digest else "不符"
    try:
        Partition(name, data)
    except (CheckError, struct.error, OverflowError, ValueError):
        # The validator may include raw volume names in its exception text.
        return len(data), checksum, "不符合"
    return len(data), checksum, "符合"


def main(argv=None):
    parser = Parser(prog="check_stock_backup.py", allow_abbrev=False,
                    description="G7615AV5 本地备份只读检查，不连接设备。")
    parser.add_argument("--backup-dir", required=True, action="append", help="本地备份目录")
    args = parser.parse_args(argv)
    if len(args.backup_dir) != 1 or not args.backup_dir[0].strip():
        parser.error("backup directory")
    try:
        directory = local_directory(args.backup_dir[0])
        files = list(directory.iterdir())
    except (OSError, ValueError):
        print("无法读取本地备份目录。请检查路径和权限，不要使用网络路径或链接。")
        return 1

    expected, issue = read_manifest(directory)
    print("分区 | 字节数 | SHA-256 清单 | 原厂格式")
    passed = True
    for name in SIZES:
        size, checksum, content = inspect(name, files, expected, issue)
        print(f"{name} | {size} | {checksum} | {content}")
        if checksum != "一致" or content != "符合":
            passed = False
    print("仅检查本地文件，无法判断设备当前状态或能否安全恢复。")
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
