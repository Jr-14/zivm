const std = @import("std");

pub fn print(io: std.Io, comptime format: []const u8, args: anytype) !void {
    // I wonder if the size of the buffer is enough
    var buffer: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writerStreaming(io, &buffer);
    try stdout.interface.print(format ++ "\n", args);
    try stdout.interface.flush();
}
