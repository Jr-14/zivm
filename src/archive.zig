const std = @import("std");
const builtin = @import("builtin");

const Archive = @This();
const testing = std.testing;

/// Example zig-aarch64-macos-0.17.1
base_file_name: []const u8,

/// Example ./zig/version
base_path: []const u8,

/// Example ./zig/version/archive/zig--aarch64-macos-0.17.1
archive_path: []const u8,

pub const ArchiveOptions = struct {
    base_path: []const u8,
    version: []const u8,
    os: std.Target.Os.Tag,
    arch: std.Target.Cpu.Arch,
};

pub fn init(io: std.Io, allocator: std.mem.Allocator, options: ArchiveOptions) !Archive {
    _ = io;
    const os = @tagName(options.os);
    const arch = @tagName(options.arch);

    const filename = try std.mem.Allocator.print(allocator, "zig-{s}-{s}-{s}", .{ arch, os, options.version });
    errdefer allocator.free(filename);

    const archive_path = try std.mem.Allocator.print(
        allocator,
        "{s}/archive/{s}",
        .{ options.base_path, filename },
    );
    errdefer allocator.free(archive_path);

    return .{
        .base_file_name = filename,
        .base_path = try allocator.dupe(u8, options.base_path),
        .archive_path = archive_path,
    };
}

pub fn deinit(self: *const Archive, allocator: std.mem.Allocator) void {
    allocator.free(self.archive_path);
    allocator.free(self.base_file_name);
    allocator.free(self.base_path);
}

pub fn exists(self: *const Archive, io: std.Io, allocator: std.mem.Allocator, dir: std.Io.Dir) !bool {
    const path = try std.mem.Allocator.print(
        allocator,
        "{s}.tar.xz",
        .{self.archive_path},
    );
    defer allocator.free(path);
    return try checkFileExists(io, dir, path);
}

pub fn deleteArchive(self: *const Archive, io: std.Io, dir: std.Io.Dir) !void {
    if (try checkFileExists(io, dir, self.archive_path)) {
        try dir.deleteTree(io, self.archive_path);
    }
}

pub fn extractArchive(
    self: *const Archive,
    io: std.Io,
    allocator: std.mem.Allocator,
    dir: std.Io.Dir,
    reader: *std.Io.Reader,
) void {
    const version_path = try std.mem.Allocator.print(
        allocator,
        "{s}/archive",
        .{self.base_path},
    );

    var decompressed = blk: {
        const comp_buffer = try allocator.alloc(u8, 16 * 1024);
        errdefer allocator.free(comp_buffer);

        break :blk try std.compress.xz.Decompress.init(reader, allocator, comp_buffer);
    };

    defer decompressed.deinit();
    const archive_dir = dir.createDirPathOpen(io, version_path, .{});
    defer archive_dir.close(io);
    try std.tar.extract(io, archive_dir, &decompressed.reader, .{});
}

pub fn getFilePath(self: *const Archive, allocator: std.mem.Allocator) []const u8 {
    const archive_file_path = try std.mem.Allocator.print(
        allocator,
        "{s}.tar.xz",
        .{self.archive_path},
    );
    return archive_file_path;
}

pub fn cleanCache() void {}

test "Archive.init" {
    const allocator = std.testing.allocator;
    const io = std.testing.io;

    const archive: Archive = try .init(io, allocator, .{
        .base_path = "some/path",
        .version = "0.17.1",
        .os = .windows,
        .arch = .x86_64,
    });
    defer archive.deinit(allocator);

    try testing.expectEqualSlices(u8, archive.base_file_name, "zig-x86_64-windows-0.17.1");
    try testing.expectEqualSlices(u8, archive.archive_path, "some/path/archive/zig-x86_64-windows-0.17.1");
    try testing.expectEqualSlices(u8, archive.base_path, "some/path");
}

fn checkFileExists(io: std.Io, dir: std.Io.Dir, path: []const u8) !bool {
    std.Io.Dir.access(dir, io, path, .{}) catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return err,
    };
    return true;
}
