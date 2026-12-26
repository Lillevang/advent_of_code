const std = @import("std");

const Allocator = std.mem.Allocator;

/// The item number of the hard copy of pi.
const item: i64 = 2026;

/// One line of the logistics software. `acc = acc + X` when `add`, otherwise `acc = X - acc`.
/// `guard` is '<', '>' or ' ' for an unconditional line.
const Instruction = struct {
    add: bool,
    value: i64,
    guard: u8 = ' ',
    limit: i64 = 0,

    fn parse(line: []const u8) !Instruction {
        var words: [9][]const u8 = undefined;
        var count: usize = 0;
        var parts = std.mem.tokenizeScalar(u8, line, ' ');
        while (parts.next()) |word| : (count += 1) {
            if (count == words.len) return error.UnknownLine;
            words[count] = word;
        }
        if (count != 5 and count != 9) return error.UnknownLine;

        const add = std.mem.eql(u8, words[3], "+");
        var instruction: Instruction = .{ .add = add, .value = try std.fmt.parseInt(i64, words[if (add) 4 else 2], 10) };
        if (count == 9) {
            instruction.guard = words[7][0];
            instruction.limit = try std.fmt.parseInt(i64, words[8], 10);
        }
        return instruction;
    }

    fn parseAll(arena: Allocator, input: []const u8) ![]Instruction {
        var program: std.ArrayList(Instruction) = .empty;
        var lines = std.mem.tokenizeAny(u8, input, "\r\n");
        while (lines.next()) |line| try program.append(arena, try parse(line));
        return program.items;
    }

    fn runs(instruction: Instruction, acc: i64) bool {
        return switch (instruction.guard) {
            '<' => acc < instruction.limit,
            '>' => acc > instruction.limit,
            else => true,
        };
    }

    /// What the line turns a value it runs on into. Fails rather than wrap around.
    fn image(instruction: Instruction, acc: i64) !i64 {
        return if (instruction.add) std.math.add(i64, acc, instruction.value) else std.math.sub(i64, instruction.value, acc);
    }

    fn apply(instruction: Instruction, acc: i64) !i64 {
        return if (instruction.runs(acc)) instruction.image(acc) else acc;
    }

    /// Cuts the values `low` to `high` at the guard: the part the line leaves alone, then the part it runs on.
    /// A part with nothing in it has its low above its high.
    fn cut(instruction: Instruction, low: i64, high: i64) struct { Span, Span } {
        const limit = instruction.limit;
        return switch (instruction.guard) {
            '<' => .{ .{ .low = @max(low, limit), .high = high }, .{ .low = low, .high = if (high < limit) high else limit - 1 } },
            '>' => .{ .{ .low = low, .high = @min(high, limit) }, .{ .low = if (low > limit) low else limit + 1, .high = high } },
            else => .{ .{ .low = low, .high = low - 1 }, .{ .low = low, .high = high } },
        };
    }
};

const Span = struct { low: i64, high: i64 };

/// A run of accumulator values, `low` to `high`, that each have `count` starting values leading to them.
const Segment = struct { low: i64, high: i64, count: i64 };

fn magnitude(value: i64) !i64 {
    return std.math.cast(i64, @abs(value)) orelse error.Overflow;
}

/// No start further from zero than this can end on the item: every line moves the accumulator by at most its own
/// number, so a start that far out stays far out.
fn reach(program: []const Instruction) !i64 {
    var bound = try magnitude(item) + 1;
    for (program) |instruction| {
        bound = try std.math.add(i64, bound, try magnitude(instruction.value));
        bound = try std.math.add(i64, bound, try magnitude(instruction.limit));
    }
    return bound;
}

/// Adds `count` to every value from `low` to `high`, as a step up at `low` and a step back down after `high`.
fn mark(arena: Allocator, change: *std.AutoHashMapUnmanaged(i64, i64), low: i64, high: i64, count: i64) !void {
    const up = try change.getOrPutValue(arena, low, 0);
    up.value_ptr.* = try std.math.add(i64, up.value_ptr.*, count);
    const down = try change.getOrPutValue(arena, try std.math.add(i64, high, 1), 0);
    down.value_ptr.* = try std.math.sub(i64, down.value_ptr.*, count);
}

/// Runs one instruction on every value at once. Each segment is cut at the guard; the part the line runs on is
/// shifted or mirrored, the rest stays, and where the two land on the same values their counts add up.
fn advance(arena: Allocator, segments: []const Segment, instruction: Instruction) ![]Segment {
    var change: std.AutoHashMapUnmanaged(i64, i64) = .empty;
    for (segments) |segment| {
        const stay, const run = instruction.cut(segment.low, segment.high);
        if (stay.low <= stay.high) try mark(arena, &change, stay.low, stay.high, segment.count);
        if (run.low <= run.high) {
            // A mirrored run comes out the other way round.
            const from = try instruction.image(if (instruction.add) run.low else run.high);
            const to = try instruction.image(if (instruction.add) run.high else run.low);
            try mark(arena, &change, from, to, segment.count);
        }
    }

    const edges = try arena.alloc(i64, change.count());
    var keys = change.keyIterator();
    for (edges) |*edge| edge.* = keys.next().?.*;
    std.mem.sort(i64, edges, {}, std.sort.asc(i64));

    var merged: std.ArrayList(Segment) = .empty;
    var count: i64 = 0;
    for (edges, 0..) |edge, index| {
        count = try std.math.add(i64, count, change.get(edge).?);
        // The last edge only ever steps back down to nothing, so there is always a next one here.
        if (count > 0) try merged.append(arena, .{ .low = edge, .high = edges[index + 1] - 1, .count = count });
    }
    return merged.items;
}

/// The location the software reports for the item.
fn partOne(arena: Allocator, input: []const u8) !i64 {
    const program = try Instruction.parseAll(arena, input);
    var acc = item;
    for (program) |instruction| acc = try instruction.apply(acc);
    return acc;
}

/// How many locations hold the item: starts with every location once and counts how many end up on it.
fn partTwo(arena: Allocator, input: []const u8) !i64 {
    const program = try Instruction.parseAll(arena, input);
    const bound = try reach(program);
    var segments: []const Segment = &.{.{ .low = -bound, .high = bound, .count = 1 }};
    for (program) |instruction| segments = try advance(arena, segments, instruction);

    var total: i64 = 0;
    for (segments) |segment| {
        if (segment.low <= item and item <= segment.high) total = try std.math.add(i64, total, segment.count);
    }
    return total;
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

    if (!std.mem.eql(u8, which, "2")) try stdout.print("{d}\n", .{try partOne(arena, input)});
    if (!std.mem.eql(u8, which, "1")) try stdout.print("{d}\n", .{try partTwo(arena, input)});
    try stdout.flush();
}

const example =
    \\acc = acc + 48 if acc < 460
    \\acc = 1538 - acc
    \\acc = 2109 - acc if acc > 1055
    \\acc = acc + 513
    \\acc = acc + -8 if acc > 1554
    \\acc = 3937 - acc
    \\acc = 4773 - acc if acc > 2385
    \\acc = acc + 1 if acc > 2380
    \\acc = 4765 - acc if acc < 2382
    \\acc = acc + -1 if acc < 2384
    \\acc = 4769 - acc if acc < 2385
    \\acc = acc + -359
    \\
;

test "the lines as they are written" {
    try std.testing.expectEqual(Instruction{ .add = true, .value = -8, .guard = '>', .limit = 1554 }, try Instruction.parse("acc = acc + -8 if acc > 1554"));
    try std.testing.expectEqual(Instruction{ .add = false, .value = 1538 }, try Instruction.parse("acc = 1538 - acc"));
}

test "a guarded line only runs on its side of the limit" {
    const mirror = try Instruction.parse("acc = 2109 - acc if acc > 1055");
    try std.testing.expectEqual(1055, try mirror.apply(1055));
    try std.testing.expectEqual(1053, try mirror.apply(1056));
    const stay, const run = mirror.cut(1000, 1100);
    try std.testing.expectEqual(Span{ .low = 1000, .high = 1055 }, stay);
    try std.testing.expectEqual(Span{ .low = 1056, .high = 1100 }, run);
}

test "where the software says the item is" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(3545, try partOne(arena.allocator(), example));
}

test "how many locations hold the item" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(40, try partTwo(arena.allocator(), example));
}
