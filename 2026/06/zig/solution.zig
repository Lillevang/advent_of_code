const std = @import("std");

const Allocator = std.mem.Allocator;

/// A light's place in the grid, or the offset between two places.
const Spot = struct {
    x: i32,
    y: i32,

    fn plus(spot: Spot, other: Spot) Spot {
        return .{ .x = spot.x + other.x, .y = spot.y + other.y };
    }

    fn minus(spot: Spot, other: Spot) Spot {
        return .{ .x = spot.x - other.x, .y = spot.y - other.y };
    }

    /// One of the eight ways to flip and rotate: bit 0 swaps the axes, bits 1 and 2 mirror them.
    fn turned(spot: Spot, way: u3) Spot {
        const swapped: Spot = if (way & 1 == 1) .{ .x = spot.y, .y = spot.x } else spot;
        return .{
            .x = if (way & 2 == 2) -swapped.x else swapped.x,
            .y = if (way & 4 == 4) -swapped.y else swapped.y,
        };
    }
};

/// A light whose place is known.
const Anchor = struct { light: u32, spot: Spot };

const anchors = [_]Anchor{
    .{ .light = 1, .spot = .{ .x = 47, .y = 30 } },
    .{ .light = 2, .spot = .{ .x = 29, .y = 59 } },
    .{ .light = 3, .spot = .{ .x = 56, .y = 35 } },
};
const small_anchors = [_]Anchor{
    .{ .light = 1, .spot = .{ .x = 11, .y = 20 } },
    .{ .light = 2, .spot = .{ .x = 10, .y = 22 } },
    .{ .light = 3, .spot = .{ .x = 12, .y = 20 } },
};

/// A distance no light is at: the mark of a number that is not a light.
const unreached = std.math.maxInt(u32);

/// The wires of the manual. Everything it allocates lives in the arena it was parsed into.
const Wiring = struct {
    /// The lights wired to each light, by its number. A number that is no light has none.
    neighbours: []const []const u32,

    /// A line `5-7,6,2` wires light 5 to lights 7, 6 and 2.
    fn parse(arena: Allocator, input: []const u8) !Wiring {
        var lists: std.ArrayList(std.ArrayList(u32)) = .empty;
        var lines = std.mem.tokenizeAny(u8, input, "\r\n");
        while (lines.next()) |line| {
            const dash = std.mem.indexOfScalar(u8, line, '-') orelse return error.MissingDash;
            const light = try std.fmt.parseInt(u32, line[0..dash], 10);
            var others = std.mem.splitScalar(u8, line[dash + 1 ..], ',');
            while (others.next()) |text| {
                const other = try std.fmt.parseInt(u32, text, 10);
                while (lists.items.len <= @max(light, other)) try lists.append(arena, .empty);
                try lists.items[light].append(arena, other);
                try lists.items[other].append(arena, light);
            }
        }
        const neighbours = try arena.alloc([]const u32, lists.items.len);
        for (neighbours, lists.items) |*slot, list| slot.* = list.items;
        return .{ .neighbours = neighbours };
    }

    fn lightCount(wiring: Wiring) usize {
        var count: usize = 0;
        for (wiring.neighbours) |others| count += @intFromBool(others.len > 0);
        return count;
    }

    /// The four corners are the only lights with two wires.
    fn corners(wiring: Wiring) ![4]u32 {
        var found: [4]u32 = undefined;
        var count: usize = 0;
        for (wiring.neighbours, 0..) |others, light| {
            if (others.len != 2) continue;
            if (count == found.len) return error.NotAGrid;
            found[count] = @intCast(light);
            count += 1;
        }
        if (count != found.len) return error.NotAGrid;
        return found;
    }

    /// How many wires lie between `start` and every light, by breadth-first search.
    fn distances(wiring: Wiring, arena: Allocator, start: u32) ![]u32 {
        const found = try arena.alloc(u32, wiring.neighbours.len);
        @memset(found, unreached);
        var queue: std.ArrayList(u32) = .empty;
        defer queue.deinit(arena);
        found[start] = 0;
        try queue.append(arena, start);
        var next: usize = 0;
        while (next < queue.items.len) : (next += 1) {
            const light = queue.items[next];
            for (wiring.neighbours[light]) |other| {
                if (found[other] != unreached) continue;
                found[other] = found[light] + 1;
                try queue.append(arena, other);
            }
        }
        return found;
    }

    fn unfolded(wiring: Wiring, arena: Allocator) ![]Spot {
        const all = try wiring.corners();
        const from_origin = try wiring.distances(arena, all[0]);
        var farthest: u32 = 0;
        for (from_origin) |distance| {
            if (distance != unreached) farthest = @max(farthest, distance);
        }
        const side = farthest / 2;
        const along = for (all[1..]) |corner| {
            if (from_origin[corner] == side) break corner;
        } else return error.NotAGrid;
        const from_along = try wiring.distances(arena, along);

        const spots = try arena.alloc(Spot, wiring.neighbours.len);
        for (spots, from_origin, from_along) |*spot, a, b| {
            if (a == unreached or b == unreached) {
                spot.* = .{ .x = 0, .y = 0 };
                continue;
            }
            const sum: i32 = @intCast(a + b);
            const difference = @as(i32, @intCast(a)) - @as(i32, @intCast(b));
            const edge: i32 = @intCast(side);
            spot.* = .{ .x = @divExact(difference + edge, 2), .y = @divExact(sum - edge, 2) };
        }
        return spots;
    }
};

/// Where `light` is once the flat grid is flipped, rotated and moved so that every anchor lies where it should.
fn located(spots: []const Spot, fixed: []const Anchor, light: u32) !Spot {
    for (0..8) |index| {
        const way: u3 = @intCast(index);
        const shift = fixed[0].spot.minus(spots[fixed[0].light].turned(way));
        const fits = for (fixed) |anchor| {
            if (!std.meta.eql(spots[anchor.light].turned(way).plus(shift), anchor.spot)) break false;
        } else true;
        if (fits) return spots[light].turned(way).plus(shift);
    }
    return error.NoOrientationFits;
}

fn partOne(arena: Allocator, input: []const u8) !u32 {
    const wiring = try Wiring.parse(arena, input);
    var from: [4][]u32 = undefined;
    for (&from, try wiring.corners()) |*slot, corner| slot.* = try wiring.distances(arena, corner);
    for (0..wiring.neighbours.len) |light| {
        const distance = from[0][light];
        if (distance == unreached) continue;
        if (from[1][light] == distance and from[2][light] == distance and from[3][light] == distance) {
            return @intCast(light);
        }
    }
    return error.NoMiddle;
}

fn partTwo(arena: Allocator, input: []const u8) !Spot {
    const wiring = try Wiring.parse(arena, input);
    const spots = try wiring.unfolded(arena);
    if (wiring.lightCount() < 10) return located(spots, &small_anchors, 7);
    return located(spots, &anchors, 2026);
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
    if (!std.mem.eql(u8, which, "1")) {
        const spot = try partTwo(arena, input);
        try stdout.print("{d},{d}\n", .{ spot.x, spot.y });
    }
    try stdout.flush();
}

const example = "7-8\n6-9,8\n1-4,6\n5-7,6,2\n9-2,4\n3-1\n8-3\n";

test "the light in the middle" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(6, try partOne(arena.allocator(), example));
}

test "where light 7 of the sample is" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(Spot{ .x = 12, .y = 22 }, try partTwo(arena.allocator(), example));
}

test "turning a spot all eight ways" {
    const spot: Spot = .{ .x = 1, .y = 2 };
    try std.testing.expectEqual(Spot{ .x = 1, .y = 2 }, spot.turned(0));
    try std.testing.expectEqual(Spot{ .x = 2, .y = 1 }, spot.turned(1));
    try std.testing.expectEqual(Spot{ .x = -1, .y = 2 }, spot.turned(2));
    try std.testing.expectEqual(Spot{ .x = -2, .y = -1 }, spot.turned(7));
}
