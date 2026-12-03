const std = @import("std");

const Allocator = std.mem.Allocator;

const Forest = []const []const u8;
const Tree = struct { row: i32, col: i32 };

fn isTree(forest: Forest, row: i32, col: i32) bool {
    if (row < 0 or col < 0 or row >= forest.len) return false;
    const line = forest[@intCast(row)];
    return col < line.len and line[@intCast(col)] == '#';
}

fn countSquares(gpa: Allocator, forest: Forest, any_rotation: bool) !u64 {
    var trees: std.ArrayList(Tree) = .empty;
    defer trees.deinit(gpa);
    for (forest, 0..) |line, row| {
        for (line, 0..) |cell, col| {
            if (cell == '#') try trees.append(gpa, .{ .row = @intCast(row), .col = @intCast(col) });
        }
    }

    var found: u64 = 0;
    for (trees.items) |a| {
        for (trees.items) |b| {
            const down = b.row - a.row;
            const right = b.col - a.col;
            if (down == 0 and right == 0) continue;
            if (!any_rotation and !(down == 0 and right > 0)) continue;
            if (isTree(forest, a.row + right, a.col - down) and isTree(forest, b.row + right, b.col - down)) found += 1;
        }
    }
    return if (any_rotation) found / 4 else found;
}

fn solve(gpa: Allocator, input: []const u8, any_rotation: bool) ![]u64 {
    var counts: std.ArrayList(u64) = .empty;
    errdefer counts.deinit(gpa);
    var rows: std.ArrayList([]const u8) = .empty;
    defer rows.deinit(gpa);

    var lines = std.mem.splitScalar(u8, input, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (line.len > 0) {
            try rows.append(gpa, line);
        } else if (rows.items.len > 0) {
            try counts.append(gpa, try countSquares(gpa, rows.items, any_rotation));
            rows.clearRetainingCapacity();
        }
    }
    if (rows.items.len > 0) try counts.append(gpa, try countSquares(gpa, rows.items, any_rotation));
    return counts.toOwnedSlice(gpa);
}

fn partOne(gpa: Allocator, input: []const u8) ![]u64 {
    return solve(gpa, input, false);
}

fn partTwo(gpa: Allocator, input: []const u8) ![]u64 {
    return solve(gpa, input, true);
}

fn printCounts(out: *std.Io.Writer, counts: []const u64) !void {
    for (counts, 0..) |count, index| {
        if (index > 0) try out.writeByte(' ');
        try out.print("{d}", .{count});
    }
    try out.writeByte('\n');
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const io = init.io;

    const args = try init.minimal.args.toSlice(arena);
    // Args: "1" or "2" selects a part, anything else is the input file path.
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

    if (!std.mem.eql(u8, which, "2")) try printCounts(stdout, try partOne(arena, input));
    if (!std.mem.eql(u8, which, "1")) try printCounts(stdout, try partTwo(arena, input));
    try stdout.flush();
}

fn expectCounts(expected: []const u64, actual: []u64) !void {
    defer std.testing.allocator.free(actual);
    try std.testing.expectEqualSlices(u64, expected, actual);
}

test "grid-aligned squares" {
    const gpa = std.testing.allocator;
    // Four small squares and the one around them.
    try expectCounts(&.{5}, try partOne(gpa, "#.#.#\n.....\n#.#.#\n.....\n#.#.#\n"));
    // A full 5x5 block: 16 + 9 + 4 + 1.
    try expectCounts(&.{30}, try partOne(gpa, "#####\n#####\n#####\n#####\n#####\n"));
}

test "a rotated square only counts with rotation allowed" {
    const gpa = std.testing.allocator;
    const diamond = "..#..\n.....\n#...#\n.....\n..#..\n";
    try expectCounts(&.{0}, try partOne(gpa, diamond));
    try expectCounts(&.{1}, try partTwo(gpa, diamond));
}

test "every square in a full block" {
    // n^2 (n^2 - 1) / 12 for n = 7.
    const block = ("#######\n" ** 7);
    try expectCounts(&.{196}, try partTwo(std.testing.allocator, block));
}

test "maps separated by blank lines are counted separately" {
    const gpa = std.testing.allocator;
    try expectCounts(&.{ 1, 0, 1 }, try partOne(gpa, "##\n##\n\n#.\n##\n\n\n#.#\n...\n#.#\n"));
    try expectCounts(&.{}, try partOne(gpa, "\n\n"));
}
