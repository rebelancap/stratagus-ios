#!/usr/bin/env python3
# One-shot: wire InnoextractBridge.mm + the innoextract/boost/lzma link flags into
# the hand-written Stratagus.xcodeproj. Idempotent-ish via assertions (run once).
import sys

p = "ios/Stratagus/Stratagus.xcodeproj/project.pbxproj"
s = open(p).read()

def ins_after(anchor, addition, what):
    global s
    if addition.strip() and addition in s:
        print(f"  skip {what} (already present)")
        return
    assert anchor in s, f"ANCHOR NOT FOUND for {what}"
    s = s.replace(anchor, anchor + addition, 1)
    print(f"  ok {what}")

# 1. PBXBuildFile
ins_after(
  '\t\tEA0000000000000000000216 /* WartoolBridge.mm in Sources */ = {isa = PBXBuildFile; fileRef = EA0000000000000000000116 /* WartoolBridge.mm */; };\n',
  '\t\tEA0000000000000000000218 /* InnoextractBridge.mm in Sources */ = {isa = PBXBuildFile; fileRef = EA0000000000000000000118 /* InnoextractBridge.mm */; };\n',
  "PBXBuildFile")

# 2. PBXFileReference (.mm + .h)
ins_after(
  '\t\tEA0000000000000000000117 /* WartoolBridge.h */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.c.h; path = WartoolBridge.h; sourceTree = "<group>"; };\n',
  '\t\tEA0000000000000000000118 /* InnoextractBridge.mm */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.cpp.objcpp; path = InnoextractBridge.mm; sourceTree = "<group>"; };\n'
  '\t\tEA0000000000000000000119 /* InnoextractBridge.h */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.c.h; path = InnoextractBridge.h; sourceTree = "<group>"; };\n',
  "PBXFileReference")

# 3. PBXGroup children
ins_after(
  '\t\t\t\tEA0000000000000000000117 /* WartoolBridge.h */,\n',
  '\t\t\t\tEA0000000000000000000118 /* InnoextractBridge.mm */,\n'
  '\t\t\t\tEA0000000000000000000119 /* InnoextractBridge.h */,\n',
  "PBXGroup")

# 4. Sources build phase
ins_after(
  '\t\t\t\tEA0000000000000000000216 /* WartoolBridge.mm in Sources */,\n',
  '\t\t\t\tEA0000000000000000000218 /* InnoextractBridge.mm in Sources */,\n',
  "Sources phase")

# 5. OTHER_LDFLAGS (both Debug+Release) - insert the new static libs after "-lstorm ".
#    innoextract before boost/lzma; boost/lzma before -lz/-lbz2 (which appear later).
needle = "-lstorm "
addlibs = "-lstorm -linnoextract -lboost_filesystem -lboost_iostreams -lboost_program_options -lboost_date_time -llzma "
if "-linnoextract" in s:
    print("  skip OTHER_LDFLAGS (already present)")
else:
    cnt = s.count(needle)
    assert cnt == 2, f"expected 2 OTHER_LDFLAGS occurrences of '{needle}', found {cnt}"
    s = s.replace(needle, addlibs)
    print(f"  ok OTHER_LDFLAGS (x{cnt})")

open(p, "w").write(s)
print("pbxproj patched.")
