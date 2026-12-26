const std = @import("std");

const Allocator = std.mem.Allocator;

/// The room the whole workshop is one recursive deployment of.
const entrance = 'T';

/// How many times the map of room names is expanded before the rooms become walls and floor.
const expansions_asked = 8;

/// Marks a pair of openings with no way between them, and a cell or node out of reach.
const no_way: i64 = -1;

/// Sides of a square, paired so that flipping the lowest bit gives the side facing it.
const Side = enum(u2) {
    up,
    down,
    left,
    right,

    fn facing(side: Side) Side {
        return @enumFromInt(@intFromEnum(side) ^ 1);
    }

    /// One step off the side, as {row, column}.
    fn ahead(side: Side) [2]i64 {
        return switch (side) {
            .up => .{ -1, 0 },
            .down => .{ 1, 0 },
            .left => .{ 0, -1 },
            .right => .{ 0, 1 },
        };
    }
};

/// An opening in the outer wall of a block: the side it is on and how many cells along that side it sits.
const Port = struct {
    side: Side,
    offset: i64,
};

/// A deployed room seen from outside: how wide it is in cells, the openings in its outer wall that lead anywhere,
/// and the fewest steps from each opening to each other one (`no_way` where there is no way through).
///
/// This is all a larger room needs to know about the rooms it is filled with, so a room of any depth is worked out
/// once per name and never drawn.
const Block = struct {
    size: i64,
    ports: []const Port,
    steps: []const []const i64,

    /// Drops the openings that reach no other opening. A way in that is also the only way out is a dead end to
    /// everything outside the block.
    fn through(arena: Allocator, size: i64, ports: []const Port, steps: []const []const i64) !Block {
        var kept: std.ArrayList(usize) = .empty;
        for (ports, 0..) |_, from| {
            const leads = for (ports, 0..) |_, to| {
                if (to != from and steps[from][to] >= 0) break true;
            } else false;
            if (leads) try kept.append(arena, from);
        }

        const kept_ports = try arena.alloc(Port, kept.items.len);
        const kept_steps = try arena.alloc([]i64, kept.items.len);
        for (kept.items, kept_ports, kept_steps) |from, *port, *row| {
            port.* = ports[from];
            row.* = try arena.alloc(i64, kept.items.len);
            for (kept.items, row.*) |to, *found| found.* = steps[from][to];
        }
        return .{ .size = size, .ports = kept_ports, .steps = kept_steps };
    }

    /// Which of the ports is on `side` at `offset`, if any.
    fn index(block: Block, side: Side, offset: i64) ?usize {
        for (block.ports, 0..) |port, nth| {
            if (port.side == side and port.offset == offset) return nth;
        }
        return null;
    }

    /// The fewest steps from any opening on the left to any opening on the right.
    fn across(block: Block) !i64 {
        var best: ?i64 = null;
        for (block.ports, block.steps) |from, row| {
            if (from.side != .left) continue;
            for (block.ports, row) |to, found| {
                if (to.side != .right or found < 0) continue;
                if (best == null or found < best.?) best = found;
            }
        }
        return best orelse error.NoWayAcross;
    }
};

/// One room type of the schematic: the room names it is filled with in recursive mode and its walls and floor in
/// mundane mode.
const Room = struct {
    name: u8,
    layout: []const []const u8,
    floor: []const []const u8,

    fn parseAll(arena: Allocator, input: []const u8) ![]Room {
        // Blank lines split the input into groups: a header, a layout and a floor for every room.
        var groups: std.ArrayList([]const []const u8) = .empty;
        var group: std.ArrayList([]const u8) = .empty;
        var lines = std.mem.splitScalar(u8, input, '\n');
        while (lines.next()) |raw| {
            const line = std.mem.trimEnd(u8, raw, "\r");
            if (line.len != 0) {
                try group.append(arena, line);
            } else if (group.items.len != 0) {
                try groups.append(arena, try group.toOwnedSlice(arena));
            }
        }
        if (group.items.len != 0) try groups.append(arena, try group.toOwnedSlice(arena));
        if (groups.items.len % 3 != 0) return error.UnknownRoom;

        const rooms = try arena.alloc(Room, groups.items.len / 3);
        for (rooms, 0..) |*room, nth| {
            // The header is `Room "T":`, the name right after the first quote.
            const header = groups.items[nth * 3][0];
            const quote = std.mem.indexOfScalar(u8, header, '"') orelse return error.MissingName;
            if (quote + 1 >= header.len) return error.MissingName;
            room.* = .{ .name = header[quote + 1], .layout = groups.items[nth * 3 + 1], .floor = groups.items[nth * 3 + 2] };
        }
        return rooms;
    }

    /// The room in mundane mode: a flood fill from each opening over the floor.
    fn mundane(room: Room, arena: Allocator) !Block {
        const width = room.floor.len;
        var ports: std.ArrayList(Port) = .empty;
        for (0..width) |along| {
            const offset: i64 = @intCast(along);
            if (room.floor[0][along] == '.') try ports.append(arena, .{ .side = .up, .offset = offset });
            if (room.floor[width - 1][along] == '.') try ports.append(arena, .{ .side = .down, .offset = offset });
            if (room.floor[along][0] == '.') try ports.append(arena, .{ .side = .left, .offset = offset });
            if (room.floor[along][width - 1] == '.') try ports.append(arena, .{ .side = .right, .offset = offset });
        }

        const steps = try arena.alloc([]i64, ports.items.len);
        for (ports.items, steps) |port, *row| {
            const seen = try room.flood(arena, room.cell(port));
            row.* = try arena.alloc(i64, ports.items.len);
            for (ports.items, row.*) |other, *found| found.* = seen[room.cell(other)];
        }
        return Block.through(arena, @intCast(width), ports.items, steps);
    }

    /// The room in recursive mode, filled with rooms that are already known as blocks.
    fn filledWith(room: Room, arena: Allocator, blocks: Blocks) !Block {
        const inside = try arena.alloc([]Block, room.layout.len);
        for (room.layout, inside) |names, *row| {
            row.* = try arena.alloc(Block, names.len);
            for (names, row.*) |name, *block| block.* = blocks.get(name) orelse return error.UnknownRoom;
        }
        const filling: Filling = try .init(arena, inside);
        return filling.block(arena);
    }

    /// The floor cell of an opening, as row * width + column.
    fn cell(room: Room, port: Port) usize {
        const width = room.floor.len;
        const along: usize = @intCast(port.offset);
        return switch (port.side) {
            .up => along,
            .down => (width - 1) * width + along,
            .left => along * width,
            .right => along * width + width - 1,
        };
    }

    /// The steps from one floor cell to every other, `no_way` for walls and floor out of reach.
    fn flood(room: Room, arena: Allocator, start: usize) ![]i64 {
        const width = room.floor.len;
        const seen = try arena.alloc(i64, width * width);
        @memset(seen, no_way);
        var queue: std.ArrayList(usize) = .empty;
        defer queue.deinit(arena);
        seen[start] = 0;
        try queue.append(arena, start);
        var head: usize = 0;
        while (head < queue.items.len) : (head += 1) {
            const at = queue.items[head];
            for (std.enums.values(Side)) |side| {
                const down, const right = side.ahead();
                const row = @as(i64, @intCast(at / width)) + down;
                const column = @as(i64, @intCast(at % width)) + right;
                if (row < 0 or column < 0 or row >= width or column >= width) continue;
                const next = @as(usize, @intCast(row)) * width + @as(usize, @intCast(column));
                if (room.floor[@intCast(row)][@intCast(column)] == '#' or seen[next] >= 0) continue;
                seen[next] = seen[at] + 1;
                try queue.append(arena, next);
            }
        }
        return seen;
    }
};

/// Every room as a block at one depth, by room name.
const Blocks = std.AutoHashMapUnmanaged(u8, Block);

const Edge = struct {
    to: usize,
    cost: i64,
};

/// A room in recursive mode as a graph. Every opening of every block inside is a node; a block joins its own
/// openings at the steps it takes to cross it, and two blocks side by side join where both have an opening, one
/// step apart.
const Filling = struct {
    inside: []const []const Block,
    /// The openings in the outer wall, dead ends included, and the node of each.
    ports: []const Port,
    outer: []const usize,
    edges: []const []const Edge,

    fn init(arena: Allocator, inside: []const []const Block) !Filling {
        const width = inside.len;
        // The node of each block's first opening; the rest of its openings follow in order.
        const first = try arena.alloc([]usize, width);
        var nodes: usize = 0;
        for (inside, first) |blocks, *starts| {
            starts.* = try arena.alloc(usize, blocks.len);
            for (blocks, starts.*) |inner, *start| {
                start.* = nodes;
                nodes += inner.ports.len;
            }
        }

        const edges = try arena.alloc([]const Edge, nodes);
        var ports: std.ArrayList(Port) = .empty;
        var outer: std.ArrayList(usize) = .empty;
        for (inside, 0..) |blocks, row| {
            for (blocks, 0..) |inner, column| {
                for (inner.ports, 0..) |port, nth| {
                    const node = first[row][column] + nth;
                    var joined: std.ArrayList(Edge) = .empty;
                    for (inner.steps[nth], 0..) |cost, other| {
                        if (other != nth and cost >= 0) try joined.append(arena, .{ .to = node - nth + other, .cost = cost });
                    }

                    const down, const right = port.side.ahead();
                    const beside_row = @as(i64, @intCast(row)) + down;
                    const beside_column = @as(i64, @intCast(column)) + right;
                    if (beside_row < 0 or beside_column < 0 or beside_row >= width or beside_column >= width) {
                        const along: i64 = @intCast(if (port.side == .up or port.side == .down) column else row);
                        try ports.append(arena, .{ .side = port.side, .offset = inner.size * along + port.offset });
                        try outer.append(arena, node);
                    } else {
                        const r: usize = @intCast(beside_row);
                        const c: usize = @intCast(beside_column);
                        if (inside[r][c].index(port.side.facing(), port.offset)) |facing| {
                            try joined.append(arena, .{ .to = first[r][c] + facing, .cost = 1 });
                        }
                    }
                    edges[node] = joined.items;
                }
            }
        }
        return .{ .inside = inside, .ports = ports.items, .outer = outer.items, .edges = edges };
    }

    /// The filled room seen from outside.
    fn block(filling: Filling, arena: Allocator) !Block {
        const steps = try arena.alloc([]i64, filling.outer.len);
        for (filling.outer, steps) |start, *row| {
            const best = try search(arena, start, filling.edges);
            row.* = try arena.alloc(i64, filling.outer.len);
            for (filling.outer, row.*) |node, *found| found.* = best[node];
        }
        const width: i64 = @intCast(filling.inside.len);
        return Block.through(arena, filling.inside[0][0].size * width, filling.ports, steps);
    }
};

const Reached = struct {
    node: usize,
    so_far: i64,

    fn nearest(_: void, a: Reached, b: Reached) std.math.Order {
        return std.math.order(a.so_far, b.so_far);
    }
};

/// Dijkstra: the fewest steps from `start` to every node, `no_way` for the ones out of reach.
fn search(arena: Allocator, start: usize, edges: []const []const Edge) ![]i64 {
    const best = try arena.alloc(i64, edges.len);
    @memset(best, no_way);
    best[start] = 0;
    var queue: std.PriorityQueue(Reached, void, Reached.nearest) = .empty;
    defer queue.deinit(arena);
    try queue.push(arena, .{ .node = start, .so_far = 0 });
    while (queue.pop()) |reached| {
        if (reached.so_far > best[reached.node]) continue;
        for (edges[reached.node]) |edge| {
            const so_far = reached.so_far + edge.cost;
            if (best[edge.to] >= 0 and best[edge.to] <= so_far) continue;
            best[edge.to] = so_far;
            try queue.push(arena, .{ .node = edge.to, .so_far = so_far });
        }
    }
    return best;
}

/// The fewest steps from the leftmost column to the rightmost one, once the entrance room's map has been expanded
/// `expansions` times and every room in it deployed in mundane mode.
fn fewestSteps(arena: Allocator, rooms: []const Room, expansions: u32) !i64 {
    // Every room as a block at every depth: first all of them in mundane mode, then each filled with the ones before.
    var blocks: Blocks = .empty;
    for (rooms) |room| try blocks.put(arena, room.name, try room.mundane(arena));
    // The entrance room's own map is one filling; each expansion is one more.
    for (0..expansions + 1) |_| {
        var filled: Blocks = .empty;
        for (rooms) |room| try filled.put(arena, room.name, try room.filledWith(arena, blocks));
        blocks = filled;
    }
    const whole = blocks.get(entrance) orelse return error.NoEntrance;
    return whole.across();
}

fn partOne(arena: Allocator, input: []const u8) !i64 {
    return fewestSteps(arena, try Room.parseAll(arena, input), expansions_asked);
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const io = init.io;

    const args = try init.minimal.args.toSlice(arena);
    // Args: a number is another number of expansions (0 gives the example's 40), anything else is the input file path.
    var expansions: u32 = expansions_asked;
    var path: []const u8 = "input";
    for (args[1..]) |arg| {
        if (std.fmt.parseInt(u32, arg, 10)) |count| {
            expansions = count;
        } else |_| {
            path = arg;
        }
    }

    const input = try std.Io.Dir.cwd().readFileAlloc(io, path, arena, .unlimited);

    var buf: [4096]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(io, &buf);
    const stdout = &stdout_writer.interface;

    try stdout.print("{d}\n", .{try fewestSteps(arena, try Room.parseAll(arena, input), expansions)});
    try stdout.flush();
}

const example =
    \\Room "T":
    \\
    \\92tt9
    \\2929t
    \\TTt2T
    \\ttt29
    \\99t9t
    \\
    \\##.##
    \\##..#
    \\..#..
    \\#...#
    \\##.##
    \\
    \\
    \\Room "t":
    \\
    \\t9tt9
    \\9t2tt
    \\t9t9t
    \\tt22t
    \\9tt29
    \\
    \\##.##
    \\##..#
    \\..#..
    \\#..##
    \\##.##
    \\
    \\
    \\Room "9":
    \\
    \\92229
    \\ttt9t
    \\t2ttt
    \\t9t29
    \\9tt9t
    \\
    \\##.##
    \\###.#
    \\..#..
    \\#.###
    \\##.##
    \\
    \\
    \\Room "2":
    \\
    \\92299
    \\222t2
    \\222t2
    \\9t222
    \\29229
    \\
    \\##.##
    \\#..##
    \\..#..
    \\##..#
    \\##.##
    \\
;

test "a mundane room seen from outside" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const rooms = try Room.parseAll(arena.allocator(), example);
    try std.testing.expectEqual(4, rooms.len);
    const block = try rooms[0].mundane(arena.allocator());
    try std.testing.expectEqual(5, block.size);
    try std.testing.expectEqual(4, block.ports.len);
    try std.testing.expectEqual(6, try block.across());
}

test "openings that lead nowhere are dropped" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    // Room "9" has an opening on every side, and none of them reaches another.
    const rooms = try Room.parseAll(arena.allocator(), example);
    const block = try rooms[2].mundane(arena.allocator());
    try std.testing.expectEqual(0, block.ports.len);
    try std.testing.expectError(error.NoWayAcross, block.across());

    const ports = [_]Port{ .{ .side = .up, .offset = 1 }, .{ .side = .left, .offset = 2 }, .{ .side = .right, .offset = 2 } };
    const steps = [_][]const i64{ &.{ 0, no_way, no_way }, &.{ no_way, 0, 7 }, &.{ no_way, 7, 0 } };
    const through = try Block.through(arena.allocator(), 5, &ports, &steps);
    try std.testing.expectEqual(2, through.ports.len);
    try std.testing.expectEqual(null, through.index(.up, 1));
    try std.testing.expectEqual(7, try through.across());
}

test "the example without expansions" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const rooms = try Room.parseAll(arena.allocator(), example);
    try std.testing.expectEqual(40, try fewestSteps(arena.allocator(), rooms, 0));
}

test "the example expanded eight times" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(19472200, try partOne(arena.allocator(), example));
}
