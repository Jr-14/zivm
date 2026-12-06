const std = @import("std");
const builtin = @import("builtin");

const Archive = @This();
const testing = std.testing;

base_file_name: []const u8,
base_path: []const u8,
archive_path: []const u8,
bin_path: []const u8,

pub const ArchiveOptions = struct {
    base_path: []const u8,
    version: []const u8,
    // os: enum(builtin.target.os.tag) {},
    os: std.Target.Os.Tag,
    // arch: builtin.target.cpu.arch,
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

    const bin_path = try std.mem.Allocator.print(
        allocator,
        "{s}/bin",
        .{options.base_path},
    );
    errdefer allocator.free(bin_path);

    return .{
        .base_file_name = filename,
        .base_path = try allocator.dupe(u8, options.base_path),
        .archive_path = archive_path,
        .bin_path = bin_path,
    };
}

pub fn deinit(self: *const Archive, allocator: std.mem.Allocator) void {
    allocator.free(self.archive_path);
    allocator.free(self.base_file_name);
    allocator.free(self.bin_path);
    allocator.free(self.base_path);
}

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
    try testing.expectEqualSlices(u8, archive.bin_path, "some/path/bin");
    try testing.expectEqualSlices(u8, archive.base_path, "some/path");
}

fn checkFileExists(io: std.Io, dir: std.Io.Dir, path: []const u8) !bool {
    std.Io.Dir.access(io, dir, path, .{}) catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return err,
    };
    return true;
}
