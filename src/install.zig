const std = @import("std");
const builtin = @import("builtin");
const Archive = @import("archive.zig");

const utils = @import("utils.zig");
const print = utils.print;

const fetch = @import("fetch.zig");
const get = fetch.fetch;
const Mirrors = fetch.Mirrors;

pub fn install(io: std.Io, allocator: std.mem.Allocator, version: []const u8) !void {
    const cwd = std.Io.Dir.cwd();

    const archive: Archive = try .init(io, allocator, .{
        .base_path = "zig/version",
        .version = version,
        .os = builtin.target.os.tag,
        .arch = builtin.target.cpu.arch,
    });
    defer archive.deinit(allocator);

    if (try archive.exists(io, allocator, cwd)) {
        std.debug.print("tar file exists!!!\n", .{});

        try archive.deleteArchive(io, cwd);
        return;
    }

    // if (try checkFileExists(io, cwd, path)) {
    //     std.debug.print("{s} exists!", .{ path });
    //     return;
    // }

    var mirrors = try Mirrors.get(io, allocator);
    defer mirrors.deinit();

    const csprng: std.Random.IoSource = .{ .io = io };
    const random = csprng.interface();
    const mirror = mirrors.rand(random);
    try print(io, "Retrieved mirror: {s}", .{mirror});

    var body: std.Io.Writer.Allocating = .init(allocator);
    defer body.deinit();

    var url_buffer: [128]u8 = undefined;
    const url = try std.fmt.bufPrint(
        &url_buffer,
        "{s}/{s}.tar.xz",
        .{ mirror, archive.base_file_name },
    );
    try print(io, "URL: {s}", .{url});
    const status = try get(io, allocator, &body.writer, .{
        .url = url,
    });
    try print(io, "status: {s} - body length: {d}\n", .{ @tagName(status), body.written().len });
    const version_path = try std.mem.Allocator.print(
        allocator,
        "{s}/archive",
        .{archive.base_path},
    );

    const archive_dir = try std.Io.Dir.cwd().createDirPathOpen(io, version_path, .{});
    defer archive_dir.close(io);

    std.debug.print("BASE PATH: {s}\n", .{version_path});
    try std.Io.Dir.cwd().createDirPath(io, version_path);

    const archive_file_path = try std.mem.Allocator.print(
        allocator,
        "{s}.tar.xz",
        .{archive.archive_path},
    );
    defer allocator.free(archive_file_path);

    std.debug.print("ARCHIVE FILE PATH: {s}\n", .{archive_file_path});
    const file = try cwd.createFile(io, archive_file_path, .{ .read = true });
    defer file.close(io);

    var file_buffer: [16 * 1024]u8 = undefined;
    var file_writer = file.writer(io, &file_buffer);
    const file_writer_interface = &file_writer.interface;

    try file_writer_interface.writeAll(body.written());
    try file_writer_interface.flush();

    var reader_buffer: [16 * 1024]u8 = undefined;
    var file_reader = file.reader(io, &reader_buffer);
    const file_reader_interface = &file_reader.interface;

    var decompressed = blk: {
        const comp_buffer = try allocator.alloc(u8, 16 * 1024);
        errdefer allocator.free(comp_buffer);

        break :blk try std.compress.xz.Decompress.init(file_reader_interface, allocator, comp_buffer);
    };
    defer decompressed.deinit();

    const relative_target = try std.mem.Allocator.print(
        allocator,
        "archive/{s}/zig",
        .{archive.base_file_name},
    );
    defer allocator.free(relative_target);

    const symlink_path = try std.mem.Allocator.print(allocator, "{s}/zig", .{archive.base_path});
    defer allocator.free(symlink_path);

    try std.tar.extract(io, archive_dir, &decompressed.reader, .{});
    try std.Io.Dir.symLink(cwd, io, relative_target, symlink_path, .{});
}

fn cleanInstall() void {}
