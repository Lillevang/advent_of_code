// Run with: zig run solution.zig [-- [1|2] [input_file]]
const std = @import("std");

/// Waypoint colors in the order they repeat along the track.
const colors = "roygbv";

/// Distance from the waypoint color at index `from` to the next one at index
/// `to`. Staying put is not an option, so the same color means a full lap of 6.
fn distance(from: usize, to: usize) u64 {
    const forward = (to + colors.len - from) % colors.len;
    return if (forward == 0) colors.len else forward;
}

fn colorIndex(instruction: u8) !usize {
    return std.mem.indexOfScalar(u8, colors, instruction) orelse error.UnknownColor;
}

/// Total distance travelled when following `program`, starting on a red waypoint.
fn partOne(program: []const u8) !u64 {
    var position: usize = 0; // index into `colors`; the robot starts on red
    var total: u64 = 0;
    for (program) |instruction| {
        if (std.ascii.isWhitespace(instruction)) continue;
        const target = try colorIndex(instruction);
        total += distance(position, target);
        position = target;
    }
    return total;
}

/// Total distance when the program is rearranged greedily: at every step the
/// robot takes whichever remaining instruction moves it the furthest.
fn partTwo(program: []const u8) !u64 {
    var remaining = [_]u64{0} ** colors.len;
    var instructions: u64 = 0;
    for (program) |instruction| {
        if (std.ascii.isWhitespace(instruction)) continue;
        remaining[try colorIndex(instruction)] += 1;
        instructions += 1;
    }

    var position: usize = 0;
    var total: u64 = 0;
    while (instructions > 0) : (instructions -= 1) {
        // Each color is a different distance away, so the best choice is unique.
        var best: usize = undefined;
        var best_distance: u64 = 0;
        for (remaining, 0..) |count, color| {
            if (count == 0) continue;
            const d = distance(position, color);
            if (d > best_distance) {
                best = color;
                best_distance = d;
            }
        }
        remaining[best] -= 1;
        total += best_distance;
        position = best;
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

    if (!std.mem.eql(u8, which, "2")) try stdout.print("{d}\n", .{try partOne(input)});
    if (!std.mem.eql(u8, which, "1")) try stdout.print("{d}\n", .{try partTwo(input)});
    try stdout.flush();
}

test "part one sample" {
    // The walkthrough in input_small: 1 + 3 + 6 + 1 + 5.
    try std.testing.expectEqual(@as(u64, 16), try partOne("obbvb"));
}

test "same color travels a full lap" {
    try std.testing.expectEqual(@as(u64, 6), try partOne("r"));
}

test "unknown color is rejected" {
    try std.testing.expectError(error.UnknownColor, partOne("ox"));
}

test "part two samples" {
    try std.testing.expectEqual(@as(u64, 32), try partTwo("rybryb"));
    try std.testing.expectEqual(@as(u64, 33), try partTwo("vrvbvg"));
    try std.testing.expectEqual(@as(u64, 55), try partTwo("groovyyoyo"));
    try std.testing.expectEqual(@as(u64, 103), try partTwo("roygbvroygbvroygbv"));
}
