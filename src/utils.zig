const std = @import("std");

pub fn print(io: std.Io, comptime format: []const u8, args: anytype) !void {
    // I wonder if the size of the buffer is enough
    var buffer: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writerStreaming(io, &buffer);
    try stdout.interface.print(format ++ "\n", args);
    try stdout.interface.flush();
}

fn checkFileExists(io: std.Io, dir: std.Io.Dir, path: []const u8) !bool {
    std.Io.Dir.access(dir, io, path, .{}) catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return err,
    };
    return true;
}
