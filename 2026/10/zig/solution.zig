const std = @import("std");

const Allocator = std.mem.Allocator;

const Spot = struct { row: i32, col: i32 };

/// The four instructions, up, right, down and left, as steps.
const steps = [_]Spot{ .{ .row = -1, .col = 0 }, .{ .row = 0, .col = 1 }, .{ .row = 1, .col = 0 }, .{ .row = 0, .col = -1 } };

/// Further than any walk on a map: the distance to a tile that cannot be reached.
const far: u32 = 1_000_000_000;

/// The most joint positions a table of broadcast distances may cover.
const table_limit: u64 = 100_000;

/// A tile that has not been given a number yet.
const unnumbered: u32 = std.math.maxInt(u32);

/// One robot under broadcast: the tiles it can stand on, numbered from 0 where it starts, and where each instruction
/// takes it from each of them.
const Walker = struct {
    shelter: u32,
    /// `after[step][tile]` is the tile the robot is on after that instruction; the same tile when a crystal is in the way.
    after: [steps.len][]const u32,
    /// `before[step][tile]` lists the tiles that instruction brings the robot to `tile` from.
    before: [steps.len][]const std.ArrayList(u32),

    fn init(arena: Allocator, shelter: u32, after: [steps.len][]const u32) !Walker {
        var before: [steps.len][]const std.ArrayList(u32) = undefined;
        for (after, &before) |targets, *slot| {
            const sources = try arena.alloc(std.ArrayList(u32), targets.len);
            @memset(sources, .empty);
            for (targets, 0..) |target, tile| try sources[target].append(arena, @intCast(tile));
            slot.* = sources;
        }
        return .{ .shelter = shelter, .after = after, .before = before };
    }

    fn tiles(walker: Walker) u32 {
        return @intCast(walker.after[0].len);
    }
};

/// The fewest broadcast instructions that bring a few of the robots home together, for every combination of tiles
/// they can be on.
const Table = struct {
    walkers: []const usize,
    sizes: []const u32,
    distance: []const u32,

    /// Works backwards from all of them being home: the positions one instruction earlier, then the ones before those.
    fn build(arena: Allocator, all: []const Walker, walkers: []const usize) !Table {
        const sizes = try arena.alloc(u32, walkers.len);
        var positions: usize = 1;
        var home: u32 = 0;
        for (walkers, sizes) |index, *size| {
            size.* = all[index].tiles();
            positions *= size.*;
            home = home * size.* + all[index].shelter;
        }
        const distance = try arena.alloc(u32, positions);
        @memset(distance, far);
        distance[home] = 0;

        const at = try arena.alloc(u32, walkers.len);
        var edge: std.ArrayList(u32) = .empty;
        var beyond: std.ArrayList(u32) = .empty;
        var earlier: std.ArrayList(u32) = .empty;
        var longer: std.ArrayList(u32) = .empty;
        try edge.append(arena, home);
        while (edge.items.len > 0) {
            beyond.clearRetainingCapacity();
            for (edge.items) |code| {
                var rest = code;
                var index = walkers.len;
                while (index > 0) {
                    index -= 1;
                    at[index] = rest % sizes[index];
                    rest /= sizes[index];
                }
                for (0..steps.len) |step| {
                    earlier.clearRetainingCapacity();
                    try earlier.append(arena, 0);
                    for (walkers, sizes, at) |walker, size, tile| {
                        longer.clearRetainingCapacity();
                        for (earlier.items) |part| {
                            for (all[walker].before[step][tile].items) |source| try longer.append(arena, part * size + source);
                        }
                        std.mem.swap(std.ArrayList(u32), &earlier, &longer);
                    }
                    for (earlier.items) |before| {
                        if (distance[before] != far) continue;
                        distance[before] = distance[code] + 1;
                        try beyond.append(arena, before);
                    }
                }
            }
            std.mem.swap(std.ArrayList(u32), &edge, &beyond);
        }
        return .{ .walkers = walkers, .sizes = sizes, .distance = distance };
    }

    /// The distance for the robots of this table, given the tile of every robot in the region.
    fn from(table: Table, at: []const u32) u32 {
        var code: usize = 0;
        for (table.walkers, table.sizes) |walker, size| code = code * size + at[walker];
        return table.distance[code];
    }
};

/// A position waiting to be searched from, with the fewest instructions any broadcast through it can come to.
const Waiting = struct {
    code: u64,
    bound: u32,

    fn lowestBound(_: void, a: Waiting, b: Waiting) std.math.Order {
        return std.math.order(a.bound, b.bound);
    }
};

/// One group of robots and the map of the area they work in.
const Region = struct {
    rows: []const []const u8,
    robots: []const Spot,
    shelters: []const Spot,

    /// The regions of a puzzle input, which blank lines keep apart.
    fn parseAll(arena: Allocator, input: []const u8) ![]Region {
        var regions: std.ArrayList(Region) = .empty;
        var rows: std.ArrayList([]const u8) = .empty;
        var lines = std.mem.splitScalar(u8, input, '\n');
        while (lines.next()) |raw| {
            const line = std.mem.trimEnd(u8, raw, "\r");
            if (line.len > 0) {
                try rows.append(arena, line);
            } else if (rows.items.len > 0) {
                try regions.append(arena, try parse(arena, try rows.toOwnedSlice(arena)));
            }
        }
        if (rows.items.len > 0) try regions.append(arena, try parse(arena, try rows.toOwnedSlice(arena)));
        return regions.items;
    }

    fn parse(arena: Allocator, rows: []const []const u8) !Region {
        var robots: std.ArrayList(Spot) = .empty;
        var shelters: std.ArrayList(Spot) = .empty;
        for (rows, 0..) |line, row| {
            for (line, 0..) |char, col| {
                const spot: Spot = .{ .row = @intCast(row), .col = @intCast(col) };
                if (char == '@') try robots.append(arena, spot);
                if (char == 'S') try shelters.append(arena, spot);
            }
        }
        return .{ .rows = rows, .robots = robots.items, .shelters = shelters.items };
    }

    /// What is on the map at `spot`; a crystal anywhere off the map.
    fn tile(region: Region, spot: Spot) u8 {
        if (spot.row < 0 or spot.col < 0 or spot.row >= region.rows.len) return '#';
        const line = region.rows[@intCast(spot.row)];
        return if (spot.col < line.len) line[@intCast(spot.col)] else '#';
    }

    /// Where `spot` is in a list with one slot for every tile of the map.
    fn slot(region: Region, spot: Spot) usize {
        return @as(usize, @intCast(spot.row)) * region.rows[0].len + @as(usize, @intCast(spot.col));
    }

    /// The fewest instructions that put every robot on a shelter of its own.
    ///
    /// Robots never cost each other a step. When one would have to pass another that is in its way, the two can swap
    /// shelters instead, and the steps add up to the same. So the answer is the cheapest way to hand out the shelters,
    /// each robot walking as if it were alone.
    ///
    /// `best[taken]` is the cheapest way to send the first robots, as many as there are shelters in `taken`, to exactly
    /// those shelters.
    fn fewestInstructions(region: Region, arena: Allocator) !u64 {
        const walks = try arena.alloc([]u32, region.robots.len);
        for (region.robots, walks) |robot, *walk| {
            const from = try region.stepsFrom(arena, robot);
            walk.* = try arena.alloc(u32, region.shelters.len);
            for (region.shelters, walk.*) |shelter, *length| length.* = from[region.slot(shelter)];
        }
        const best = try arena.alloc(u32, @as(usize, 1) << @intCast(region.shelters.len));
        @memset(best, far);
        best[0] = 0;
        var fewest = far;

        for (0..best.len) |taken| {
            if (best[taken] == far) continue;
            const robot = @popCount(taken);
            if (robot == region.robots.len) {
                fewest = @min(fewest, best[taken]);
                continue;
            }
            for (0..region.shelters.len) |shelter| {
                const it = @as(usize, 1) << @intCast(shelter);
                if (taken & it != 0 or walks[robot][shelter] == far) continue;
                const cost = best[taken] + walks[robot][shelter];
                if (cost < best[taken | it]) best[taken | it] = cost;
            }
        }
        if (fewest == far) return error.ShelterOutOfReach;
        return fewest;
    }

    /// Part two: the fewest instructions, each one followed by every robot that can, that end with all the robots on a
    /// shelter at once.
    ///
    /// Every robot is walled in with one shelter, so robots never meet and a position is just the tile of each robot.
    /// There are far too many of those to visit them all (17 tiles each for 12 robots), so the search is steered by
    /// tables: the robots are split into small groups, and for a group alone the exact answer from every position fits
    /// in memory. The whole region needs at least as many instructions as its slowest group, and following the positions
    /// where that bound plus the instructions already sent is lowest reaches the answer without visiting most of the
    /// others.
    fn fewestBroadcasts(region: Region, arena: Allocator) !u64 {
        const walkers = try arena.alloc(Walker, region.robots.len);
        for (region.robots, walkers) |robot, *walker| walker.* = try region.walkerFrom(arena, robot);
        const groups = try grouped(arena, walkers);
        const tables = try arena.alloc(Table, groups.len);
        for (groups, tables) |group, *table| table.* = try Table.build(arena, walkers, group.items);

        // A position is one number, the tile of each robot as a digit. It has to fit in 64 bits.
        var home: u64 = 0;
        for (walkers) |walker| home = try std.math.add(u64, try std.math.mul(u64, home, walker.tiles()), walker.shelter);
        var sent: std.AutoHashMapUnmanaged(u64, u32) = .empty;
        try sent.put(arena, 0, 0);
        var queue: std.PriorityQueue(Waiting, void, Waiting.lowestBound) = .empty;
        try queue.push(arena, .{ .code = 0, .bound = 0 });

        const at = try arena.alloc(u32, walkers.len);
        const moved = try arena.alloc(u32, walkers.len);
        while (queue.pop()) |waiting| {
            const so_far = sent.get(waiting.code).?;
            if (waiting.code == home) return so_far;
            var rest = waiting.code;
            var index = walkers.len;
            while (index > 0) {
                index -= 1;
                at[index] = @intCast(rest % walkers[index].tiles());
                rest /= walkers[index].tiles();
            }
            // Reached again with fewer instructions since it was queued.
            if (waiting.bound > so_far + stillNeeded(tables, at)) continue;

            for (0..steps.len) |step| {
                var after: u64 = 0;
                for (walkers, at, moved) |walker, from, *to| {
                    to.* = walker.after[step][from];
                    after = after * walker.tiles() + to.*;
                }
                if ((sent.get(after) orelse far) <= so_far + 1) continue;
                const needed = stillNeeded(tables, moved);
                if (needed == far) continue;
                try sent.put(arena, after, so_far + 1);
                try queue.push(arena, .{ .code = after, .bound = so_far + 1 + needed });
            }
        }
        return error.NoBroadcastBringsThemHome;
    }

    /// A bound on the instructions still to send: what the slowest group needs on its own.
    fn stillNeeded(tables: []const Table, at: []const u32) u32 {
        var most: u32 = 0;
        for (tables) |table| most = @max(most, table.from(at));
        return most;
    }

    /// Splits the robots, in order, into groups as large as a table can cover.
    fn grouped(arena: Allocator, walkers: []const Walker) ![]std.ArrayList(usize) {
        var groups: std.ArrayList(std.ArrayList(usize)) = .empty;
        var covered: u64 = 1;
        for (walkers, 0..) |walker, index| {
            if (groups.items.len == 0 or covered * walker.tiles() > table_limit) {
                try groups.append(arena, .empty);
                covered = walker.tiles();
            } else {
                covered *= walker.tiles();
            }
            try groups.items[groups.items.len - 1].append(arena, index);
        }
        return groups.items;
    }

    /// The robot starting at `start` as a walker: the tiles it can get to, and where the four instructions take it from
    /// each.
    fn walkerFrom(region: Region, arena: Allocator, start: Spot) !Walker {
        const number = try arena.alloc(u32, region.rows.len * region.rows[0].len);
        @memset(number, unnumbered);
        number[region.slot(start)] = 0;
        var reached: std.ArrayList(Spot) = .empty;
        try reached.append(arena, start);
        var visited: usize = 0;
        while (visited < reached.items.len) : (visited += 1) {
            const spot = reached.items[visited];
            for (steps) |step| {
                const near: Spot = .{ .row = spot.row + step.row, .col = spot.col + step.col };
                if (region.tile(near) == '#' or number[region.slot(near)] != unnumbered) continue;
                number[region.slot(near)] = @intCast(reached.items.len);
                try reached.append(arena, near);
            }
        }

        var home: ?Spot = null;
        var homes: usize = 0;
        var robots: usize = 0;
        for (reached.items) |spot| {
            if (region.tile(spot) == '@') robots += 1;
            if (region.tile(spot) == 'S') {
                homes += 1;
                home = spot;
            }
        }
        // Broadcast needs every robot walled in alone with one shelter.
        if (robots != 1 or homes != 1) return error.NotWalledInAlone;

        var after: [steps.len][]const u32 = undefined;
        for (steps, &after) |step, *targets| {
            const row = try arena.alloc(u32, reached.items.len);
            for (reached.items, row) |spot, *target| {
                const near: Spot = .{ .row = spot.row + step.row, .col = spot.col + step.col };
                target.* = if (region.tile(near) == '#') number[region.slot(spot)] else number[region.slot(near)];
            }
            targets.* = row;
        }
        return Walker.init(arena, number[region.slot(home.?)], after);
    }

    /// The length of the shortest walk from `start` to every tile, `far` for one it cannot reach.
    fn stepsFrom(region: Region, arena: Allocator, start: Spot) ![]u32 {
        const length = try arena.alloc(u32, region.rows.len * region.rows[0].len);
        @memset(length, far);
        length[region.slot(start)] = 0;
        var edge: std.ArrayList(Spot) = .empty;
        var beyond: std.ArrayList(Spot) = .empty;
        try edge.append(arena, start);
        while (edge.items.len > 0) {
            beyond.clearRetainingCapacity();
            for (edge.items) |spot| {
                for (steps) |step| {
                    const near: Spot = .{ .row = spot.row + step.row, .col = spot.col + step.col };
                    if (region.tile(near) == '#' or length[region.slot(near)] != far) continue;
                    length[region.slot(near)] = length[region.slot(spot)] + 1;
                    try beyond.append(arena, near);
                }
            }
            std.mem.swap(std.ArrayList(Spot), &edge, &beyond);
        }
        return length;
    }
};

fn partOne(arena: Allocator, input: []const u8) !u64 {
    var product: u64 = 1;
    for (try Region.parseAll(arena, input)) |region| product *= try region.fewestInstructions(arena);
    return product;
}

fn partTwo(arena: Allocator, input: []const u8) !u64 {
    var product: u64 = 1;
    for (try Region.parseAll(arena, input)) |region| product *= try region.fewestBroadcasts(arena);
    return product;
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
    \\###################
    \\#@#...#@....#@....#
    \\#.#.#.#.###.#.#####
    \\#...#.#.#.#.#.#...#
    \\#.#####.#.#.#.#.#.#
    \\#....S#...#S#...#S#
    \\###################
    \\
    \\#########################
    \\#@..#.#@....#@..#.#@....#
    \\#.###.#.#####.#.#.#####.#
    \\#.....#.#...#.#.#.#.#...#
    \\#####.#.#.###.###.#.#.###
    \\#....S#....S#....S#....S#
    \\#########################
    \\
    \\#########################
    \\#@..#...#@....#.#@......#
    \\#.#.#.#.#.#####.#.#.#####
    \\#.#...#.#.#.....#.#.....#
    \\#.#######.#.###.#.#####.#
    \\#...#...#.#...#.#.#...#.#
    \\#.#.#.###.###.#.#.###.#.#
    \\#.#....S#.....#S#...#..S#
    \\#########################
    \\
;

test "the fewest instructions of the sample" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(48384, try partOne(arena.allocator(), example));
}

test "the fewest broadcasts of the sample" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(11424, try partTwo(arena.allocator(), example));
}

test "robots swap shelters rather than pass each other" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    // Each robot takes the shelter on its own side, 1 + 1.
    try std.testing.expectEqual(2, try partOne(arena.allocator(), "######\n#S@@S#\n######\n"));
    // Both shelters are to the right, so the robots walk 2 + 2 however they are handed out.
    try std.testing.expectEqual(4, try partOne(arena.allocator(), "######\n#@@SS#\n######\n"));
}

test "a robot stopped by a crystal waits for the others" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    // Right twice brings the first home; the second is home after one and stays there against the crystal.
    try std.testing.expectEqual(2, try partTwo(arena.allocator(), "########\n#@.S#@S#\n########\n"));
}

test "broadcast needs every robot walled in alone" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectError(error.NotWalledInAlone, partTwo(arena.allocator(), "######\n#S@@S#\n######\n"));
}
