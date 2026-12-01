// Run with: zig run solution.zig [-- 1|2]
const std = @import("std");

fn partOne(gpa: std.mem.Allocator, input: []const u8) !u64 {
    _ = gpa;
    var lines = std.mem.tokenizeScalar(u8, input, '\n');
    var count: u64 = 0;
    while (lines.next()) |line| {
        _ = line;
        count += 1;
    }
    // TODO: implement
    return count;
}

fn partTwo(gpa: std.mem.Allocator, input: []const u8) !u64 {
    _ = gpa;
    _ = input;
    // TODO: implement
    return 0;
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const io = init.io;

    const input = try std.Io.Dir.cwd().readFileAlloc(io, "input", arena, .unlimited);
    const args = try init.minimal.args.toSlice(arena);
    const which: []const u8 = if (args.len > 1) args[1] else "both";

    var buf: [4096]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(io, &buf);
    const stdout = &stdout_writer.interface;

    if (!std.mem.eql(u8, which, "2")) try stdout.print("{d}\n", .{try partOne(arena, input)});
    if (!std.mem.eql(u8, which, "1")) try stdout.print("{d}\n", .{try partTwo(arena, input)});
    try stdout.flush();
}

test "part one sample" {
    const sample =
        \\
    ;
    try std.testing.expectEqual(@as(u64, 0), try partOne(std.testing.allocator, sample));
}
