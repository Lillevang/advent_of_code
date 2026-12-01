// Run with: zig run solution.zig [-- [1|2] [input_file]]
const std = @import("std");

const Entry = struct { value: u64, count: u64 };

/// Most frequent first; ties broken by the smaller value so the result is deterministic.
fn byCountDesc(_: void, a: Entry, b: Entry) bool {
    if (a.count != b.count) return a.count > b.count;
    return a.value < b.value;
}

/// Least frequent first; ties broken by the smaller value.
fn byCountAsc(_: void, a: Entry, b: Entry) bool {
    if (a.count != b.count) return a.count < b.count;
    return a.value < b.value;
}

/// Counts every number in the input, sorts with `lessThan` and multiplies the first three.
fn productOfFirstThree(
    gpa: std.mem.Allocator,
    input: []const u8,
    comptime lessThan: fn (void, Entry, Entry) bool,
) !u64 {
    var counts: std.AutoHashMapUnmanaged(u64, u64) = .empty;
    defer counts.deinit(gpa);

    var lines = std.mem.tokenizeAny(u8, input, "\r\n");
    while (lines.next()) |line| {
        const trimmed = std.mem.trim(u8, line, " \t");
        if (trimmed.len == 0) continue;
        const value = try std.fmt.parseInt(u64, trimmed, 10);
        const gop = try counts.getOrPut(gpa, value);
        if (!gop.found_existing) gop.value_ptr.* = 0;
        gop.value_ptr.* += 1;
    }

    if (counts.count() < 3) return error.NotEnoughDistinctNumbers;

    const entries = try gpa.alloc(Entry, counts.count());
    defer gpa.free(entries);
    var it = counts.iterator();
    var i: usize = 0;
    while (it.next()) |kv| : (i += 1) {
        entries[i] = .{ .value = kv.key_ptr.*, .count = kv.value_ptr.* };
    }
    std.mem.sort(Entry, entries, {}, lessThan);

    return entries[0].value * entries[1].value * entries[2].value;
}

fn partOne(gpa: std.mem.Allocator, input: []const u8) !u64 {
    return productOfFirstThree(gpa, input, byCountDesc);
}

fn partTwo(gpa: std.mem.Allocator, input: []const u8) !u64 {
    return productOfFirstThree(gpa, input, byCountAsc);
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const io = init.io;

    // Args: "1" or "2" selects a part, anything else is the input file path.
    const args = try init.minimal.args.toSlice(arena);
    var which: []const u8 = "both";
    var path: []const u8 = "input";
    for (args[1..]) |arg| {
        if (std.mem.eql(u8, arg, "1") or std.mem.eql(u8, arg, "2")) {
            which = arg;
        } else {
            path = arg;
        }
    }

    const input = try std.Io.Dir.cwd().readFileAlloc(io, path, arena, .unlimited);

    var buf: [4096]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(io, &buf);
    const stdout = &stdout_writer.interface;

    if (!std.mem.eql(u8, which, "2")) try stdout.print("{d}\n", .{try partOne(arena, input)});
    if (!std.mem.eql(u8, which, "1")) try stdout.print("{d}\n", .{try partTwo(arena, input)});
    try stdout.flush();
}

test "part one sample" {
    const sample = @embedFile("input_small");
    // 57 appears 6 times, 43 five times, 76 four times.
    try std.testing.expectEqual(@as(u64, 57 * 43 * 76), try partOne(std.testing.allocator, sample));
}

test "part two sample" {
    const sample = @embedFile("input_small");
    // 55 appears once, 45 twice, 78 three times.
    try std.testing.expectEqual(@as(u64, 55 * 45 * 78), try partTwo(std.testing.allocator, sample));
}
