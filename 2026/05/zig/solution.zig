const std = @import("std");

const Allocator = std.mem.Allocator;

/// The largest value the screen of part two can show: four digits.
const screen_limit: u64 = 9_999;

/// One button of the microwave: what pressing it does to the displayed value.
const Button = union(enum) {
    /// `[A]`: writes A after the digits on the screen. A lone 0 is replaced.
    append: []const u8,
    /// `[*A]`
    multiply: u64,
    /// `[/A]`, rounded down.
    divide: u64,
    /// `[A->B]`: every A on the screen becomes B.
    replace: struct { from: []const u8, to: []const u8 },
    /// `[oct]`: the screen shows the value's octal digits, read as decimal.
    octal,
    /// `[bksp]`: drops the last digit. A single digit leaves 0.
    backspace,

    fn parse(label: []const u8) !Button {
        const name = std.mem.trim(u8, label, "[]");
        if (std.mem.eql(u8, name, "oct")) return .octal;
        if (std.mem.eql(u8, name, "bksp")) return .backspace;
        if (name[0] == '*') return .{ .multiply = try std.fmt.parseInt(u64, name[1..], 10) };
        if (name[0] == '/') return .{ .divide = try std.fmt.parseInt(u64, name[1..], 10) };
        if (std.mem.indexOf(u8, name, "->")) |arrow| {
            return .{ .replace = .{ .from = name[0..arrow], .to = name[arrow + 2 ..] } };
        }
        return .{ .append = name };
    }

    /// What the screen shows after the press. Fails when that does not fit in 64 bits or in `digits_max` digits,
    /// far beyond anything a screen shows.
    fn press(button: Button, value: u64) !u64 {
        var shown: [digits_max]u8 = undefined;
        var result: [digits_max]u8 = undefined;
        switch (button) {
            .multiply => |factor| return std.math.mul(u64, value, factor),
            .divide => |divisor| return value / divisor,
            .backspace => return value / 10,
            .octal => return std.fmt.parseInt(u64, try std.fmt.bufPrint(&shown, "{o}", .{value}), 10),
            .append => |digits| {
                if (value == 0) return std.fmt.parseInt(u64, digits, 10);
                return std.fmt.parseInt(u64, try std.fmt.bufPrint(&shown, "{d}{s}", .{ value, digits }), 10);
            },
            .replace => |pair| {
                const before = try std.fmt.bufPrint(&shown, "{d}", .{value});
                const size = std.mem.replacementSize(u8, before, pair.from, pair.to);
                if (size > result.len) return error.NoSpaceLeft;
                _ = std.mem.replace(u8, before, pair.from, pair.to, &result);
                return std.fmt.parseInt(u64, result[0..size], 10);
            },
        }
    }

    const digits_max = 64;
};

fn parseButtons(gpa: Allocator, input: []const u8) ![]Button {
    var buttons: std.ArrayList(Button) = .empty;
    errdefer buttons.deinit(gpa);
    var labels = std.mem.tokenizeAny(u8, input, " \t\r\n");
    while (labels.next()) |label| try buttons.append(gpa, try Button.parse(label));
    return buttons.toOwnedSlice(gpa);
}

/// The sum of every value the screen can show starting from 0, in at most `presses` presses (null: as many as it
/// takes). A press that would show more than `limit` does nothing (null: the screen has no limit).
///
/// Each round presses every button on the values that were new in the round before; a value seen earlier would only
/// lead where it already led. With a limit there are finitely many values, so the rounds run dry.
fn sumReachable(gpa: Allocator, buttons: []const Button, presses: ?usize, limit: ?u64) !u64 {
    var seen: std.AutoHashMapUnmanaged(u64, void) = .empty;
    defer seen.deinit(gpa);
    var frontier: std.ArrayList(u64) = .empty;
    defer frontier.deinit(gpa);
    var found: std.ArrayList(u64) = .empty;
    defer found.deinit(gpa);

    try seen.put(gpa, 0, {});
    try frontier.append(gpa, 0);
    var total: u64 = 0;
    var round: usize = 0;
    while (frontier.items.len > 0 and (presses == null or round < presses.?)) : (round += 1) {
        found.clearRetainingCapacity();
        for (frontier.items) |value| {
            for (buttons) |button| {
                const shown = try button.press(value);
                if (limit != null and shown > limit.?) continue;
                const entry = try seen.getOrPut(gpa, shown);
                if (entry.found_existing) continue;
                try found.append(gpa, shown);
                total += shown;
            }
        }
        std.mem.swap(std.ArrayList(u64), &frontier, &found);
    }
    return total;
}

fn partOne(gpa: Allocator, input: []const u8) !u64 {
    const buttons = try parseButtons(gpa, input);
    defer gpa.free(buttons);
    return sumReachable(gpa, buttons, 3, null);
}

fn partTwo(gpa: Allocator, input: []const u8) !u64 {
    const buttons = try parseButtons(gpa, input);
    defer gpa.free(buttons);
    return sumReachable(gpa, buttons, null, screen_limit);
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

const example = "[9] [*9] [/2] [1->9] [oct] [bksp]\n";

fn pressed(label: []const u8, value: u64) !u64 {
    return (try Button.parse(label)).press(value);
}

test "each button from the puzzle text" {
    try std.testing.expectEqual(3, try pressed("[3]", 0));
    try std.testing.expectEqual(33, try pressed("[3]", 3));
    try std.testing.expectEqual(0, try pressed("[*11]", 0));
    try std.testing.expectEqual(1353, try pressed("[*11]", 123));
    try std.testing.expectEqual(16, try pressed("[/7]", 118));
    try std.testing.expectEqual(2, try pressed("[/7]", 16));
    try std.testing.expectEqual(808, try pressed("[1->8]", 101));
    try std.testing.expectEqual(8, try pressed("[0->8]", 0));
    try std.testing.expectEqual(173, try pressed("[oct]", 123));
    try std.testing.expectEqual(255, try pressed("[oct]", 173));
    try std.testing.expectEqual(2, try pressed("[bksp]", 26));
    try std.testing.expectEqual(0, try pressed("[bksp]", 2));
    try std.testing.expectEqual(0, try pressed("[bksp]", 0));
}

test "a replacement may be longer or shorter than what it replaces" {
    try std.testing.expectEqual(99299, try pressed("[1->99]", 121));
    try std.testing.expectEqual(34, try pressed("[12->3]", 124));
    try std.testing.expectEqual(34, try pressed("[1->0]", 134)); // "034"
}

test "at most three presses" {
    try std.testing.expectEqual(4268, try partOne(std.testing.allocator, example));
}

test "any number of presses on a four-digit screen" {
    try std.testing.expectEqual(35332647, try partTwo(std.testing.allocator, example));
}
