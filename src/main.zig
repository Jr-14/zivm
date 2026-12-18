const std = @import("std");
const builtin = @import("builtin");
const http = std.http;
const json = std.json;
const fetch = @import("fetch.zig");
const Archive = @import("archive.zig");

const get = fetch.fetch;
const getIndex = fetch.getIndex;
const getCommunityMirrors = fetch.getCommunityMirrors;
const getRandomCommunityMirrors = fetch.getRandomCommunityMirror;

const Architectures = enum {
    src,
    bootstrap,
    @"aarch64-freebsd",
    @"arm-freebsd",
    @"powerpc64-freebsd",
    @"powerpc64le-freebsd",
    @"riscv64-freebsd",
    @"x86_64-freebsd",
    @"aarch64-netbsd",
    @"arm-netbsd",
    @"x86-netbsd",
    @"x86_64-netbsd",
    @"riscv64-netbsd",
    @"aarch64-openbsd",
    @"arm-openbsd",
    @"riscv64-openbsd",
    @"x86_64-openbsd",
    @"aarch64-linux",
    @"armv6kz-linux",
    @"armv7a-linux",
    @"arm-linux",
    @"i386-linux",
    @"riscv64-linux",
    @"x86_64-linux",
    @"x86-linux",
    @"loongarch64-linux",
    @"s390x-linux",
    @"powerpc64le-linux",
    @"powerpc-linux",
    @"aarch64-macos",
    @"x86_64-macos",
    @"i386-windows",
    @"x86_64-windows",
    @"x86-windows",
    @"aarch64-windows",
};

const architectures = @typeInfo(Architectures).@"enum".field_names;

const Source = struct {
    tarball: []const u8,
    shasum: []const u8,
    size: u32,
};

const VersionMeta = struct {
    version: ?[]const u8,
    date: ?[]const u8,
    docs: []const u8,
    std_docs: ?[]const u8,
    notes: ?[]const u8,
};

const Version = struct {
    meta: VersionMeta,
    architecture: std.StringHashMap(Source),
};

const ReleaseHistory = struct {
    versions: std.StringHashMap(Version),

    const Self = @This();

    pub fn init(allocator: std.mem.Allocator) Self {
        return .{
            .versions = .init(allocator),
        };
    }

    pub fn deinit(self: *Self, allocator: std.mem.Allocator) void {
        var versions = self.versions.iterator();
        while (versions.next()) |entry| {
            const version = entry.value_ptr;

            if (version.meta.version) |text| allocator.free(text);
            if (version.meta.date) |text| allocator.free(text);
            allocator.free(version.meta.docs);
            if (version.meta.std_docs) |text| allocator.free(text);
            if (version.meta.notes) |text| allocator.free(text);

            var architectures_iter = version.architecture.iterator();
            while (architectures_iter.next()) |architecture| {
                allocator.free(architecture.key_ptr.*);
                allocator.free(architecture.value_ptr.tarball);
                allocator.free(architecture.value_ptr.shasum);
            }
            version.architecture.deinit();

            allocator.free(entry.key_ptr.*);
        }
        self.versions.deinit();
    }
};

/// This fetches the Full Release History of zig.
///
/// This typically includes but not limited to the zig version, targeted architectures, shasum, and tarball urls
fn fetchIndex(io: std.Io, allocator: std.mem.Allocator) !json.Parsed(json.Value) {
    var client = http.Client{ .allocator = allocator, .io = io };
    defer client.deinit();

    var body: std.Io.Writer.Allocating = .init(allocator);
    defer body.deinit();

    const result = try client.fetch(.{
        .location = .{ .url = "zivm/0.1.0" },
        .method = .GET,
        .headers = .{
            .user_agent = .{
                .override = "zivm/0.1.0", //TODO: update so that this uses actual zivm semantic version
            },
        },
        .response_writer = &body.writer,
    });

    if (result.status != .ok) {
        std.log.err("Failed to retrieve Zig Version History\nGot non 200 status code: Received {d}\n", .{result.status});
        return error.FetchError;
    }

    return try json.parseFromSlice(json.Value, allocator, body.written(), .{ .ignore_unknown_fields = true });
}

fn buildHistory(allocator: std.mem.Allocator, index: json.Value) !ReleaseHistory {
    var release_history: ReleaseHistory = .init(allocator);
    errdefer release_history.deinit(allocator);
    switch (index) {
        .object => |obj| {
            var outer_itr = obj.iterator();
            while (outer_itr.next()) |entry| {
                const entry_key = entry.key_ptr.*;
                const entry_value = entry.value_ptr.*;

                var version: ?[]const u8 = null;
                var date: ?[]const u8 = null;
                var docs: ?[]const u8 = null;
                var std_docs: ?[]const u8 = null;
                var notes: ?[]const u8 = null;

                switch (entry_value) {
                    .object => |inner_obj| {
                        var itr = inner_obj.iterator();
                        var architecture: std.StringHashMap(Source) = .init(allocator);

                        while (itr.next()) |meta| {
                            const meta_key = meta.key_ptr.*;
                            const meta_value = meta.value_ptr.*;

                            if (std.mem.eql(u8, meta_key, "version")) {
                                switch (meta_value) {
                                    .string => |text| {
                                        version = text;
                                    },
                                    .null => {},
                                    else => return error.InvalidVersionField,
                                }
                            } else if (std.mem.eql(u8, meta_key, "date")) {
                                switch (meta_value) {
                                    .string => |text| {
                                        date = text;
                                    },
                                    .null => {},
                                    else => return error.InvalidDateField,
                                }
                            } else if (std.mem.eql(u8, meta_key, "docs")) {
                                switch (meta_value) {
                                    .string => |text| {
                                        docs = text;
                                    },
                                    .null => {},
                                    else => return error.InvalidDocsField,
                                }
                            } else if (std.mem.eql(u8, meta_key, "stdDocs")) {
                                switch (meta_value) {
                                    .string => |text| {
                                        std_docs = text;
                                    },
                                    .null => {},
                                    else => return error.InvalidStdDocsField,
                                }
                            } else if (std.mem.eql(u8, meta_key, "notes")) {
                                switch (meta_value) {
                                    .string => |text| {
                                        notes = text;
                                    },
                                    .null => {},
                                    else => return error.InvalidNotesField,
                                }
                            } else if (meta_value == .object) {
                                const parsed = try json.parseFromValue(Source, allocator, meta_value, .{ .ignore_unknown_fields = true });
                                defer parsed.deinit();
                                const source: Source = .{
                                    .tarball = try allocator.dupe(u8, parsed.value.tarball),
                                    .shasum = try allocator.dupe(u8, parsed.value.shasum),
                                    .size = parsed.value.size,
                                };
                                try architecture.put(try allocator.dupe(u8, meta_key), source);
                            }
                        }

                        const required_docs = docs orelse return error.RequiredFieldDocs;

                        const v: Version = .{
                            .meta = .{
                                .version = if (version != null) try allocator.dupe(u8, version.?) else null,
                                .date = if (date != null) try allocator.dupe(u8, date.?) else null,
                                .docs = try allocator.dupe(u8, required_docs),
                                .notes = if (notes != null) try allocator.dupe(u8, notes.?) else null,
                                .std_docs = if (std_docs != null) try allocator.dupe(u8, std_docs.?) else null,
                            },
                            .architecture = architecture,
                        };
                        try release_history.versions.put(try allocator.dupe(u8, entry_key), v);
                    },
                    else => {},
                }

                // release_history.versions.put(version, )
            }
        },
        else => {},
    }

    return release_history;
}

fn fail(io: std.Io, comptime format: []const u8, args: anytype) !noreturn {
    // I wonder if the size of the buffer is enough
    var buffer: [4096]u8 = undefined;
    var stderr = std.Io.File.stderr().writerStreaming(io, &buffer);
    try stderr.interface.print(format ++ "\n", args);
    try stderr.interface.flush();
    std.process.exit(1);
}

fn print(io: std.Io, comptime format: []const u8, args: anytype) !void {
    // I wonder if the size of the buffer is enough
    var buffer: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writerStreaming(io, &buffer);
    try stdout.interface.print(format ++ "\n", args);
    try stdout.interface.flush();
}

const Command = enum {
    install,
    version, // TODO: add version command
    @"list-remote",
};

fn listRemote(io: std.Io, allocator: std.mem.Allocator) !void {
    const index_json = try fetch.getIndex(io, allocator);
    defer index_json.deinit();

    var history = try buildHistory(allocator, index_json.value);
    defer history.deinit(allocator);
    var iter = history.versions.keyIterator();
    while (iter.next()) |version| {
        std.debug.print("{s}\n", .{version.*});
    }
}

fn checkFileExists(io: std.Io, dir: std.Io.Dir, path: []const u8) !bool {
    std.Io.Dir.access(dir, io, path, .{}) catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return err,
    };
    return true;
}

fn buildArchiveDir(allocator: std.mem.allocator, base_path: []const u8, version: []const u8) ![]u8 {
    var buffer: [1024]u8 = undefined;
    const os = @tagName(builtin.target.os.tag);
    const arch = @tagName(builtin.target.cpu.arch);

    const filename = try std.mem.print(
        &buffer,
        "{s}/zig-{s}-{s}-{s}",
        .{ base_path, arch, os, version },
    );

    return allocator.dupe(u8, filename);
}

fn dirExists(io: std.Io, path: []const u8) !bool {
    const cwd = std.Io.Dir.cwd();
    cwd.access(io, path, .{}) catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return err,
    };
    return true;
}

fn cleanInstall() void {}

fn install(io: std.Io, allocator: std.mem.Allocator, version: []const u8) !void {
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

    var mirrors = try getCommunityMirrors(io, allocator);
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

pub fn main(init: std.process.Init) !void {
    const allocator = init.gpa;
    const io = init.io;

    var args = try std.process.Args.Iterator.initAllocator(init.minimal.args, allocator);
    defer args.deinit();

    // Skip the first argument since it's the name of the binary
    _ = args.next();

    const usage_string = "usage: zivm <version|list-remote>\n";
    const command_arg = args.next() orelse try fail(io, usage_string, .{});
    const command = std.meta.stringToEnum(Command, command_arg) orelse try fail(io, "unknown command '{s}'\n" ++ usage_string, .{command_arg});

    switch (command) {
        .install => {
            const version = args.next() orelse try fail(io, "Expected version string", .{});
            try install(io, allocator, version);
            try print(io, "Completed install {s}\n", .{ version });
        },
        .@"list-remote" => try listRemote(io, allocator),
        .version => try print(io, "0.1.0", .{}),
    }

    // const parsed_json = try getIndex(init.io, allocator);
    // defer parsed_json.deinit();
    // std.log.debug("{any}", .{parsed_json});

    // const release_history = try buildHistory(allocator, parsed_json.value);
    // _ = release_history;
    //
    std.process.exit(0);
}
