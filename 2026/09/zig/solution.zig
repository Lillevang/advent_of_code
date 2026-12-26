const std = @import("std");

const Allocator = std.mem.Allocator;

/// The four sides of a tile, clockwise from the top, as steps `{row, col}`. The side facing back is two further on.
const sides = [4][2]i32{ .{ -1, 0 }, .{ 0, 1 }, .{ 1, 0 }, .{ 0, -1 } };

const up = 1;
const right = 2;
const down = 4;
const left = 8;

/// A trace: its character, the sides it connects to (one bit per side) and its base print time.
const Shape = struct {
    char: u8,
    links: u4,
    time: u64,
};

const shapes = [_]Shape{
    .{ .char = '|', .links = up | down, .time = 2 },
    .{ .char = '-', .links = left | right, .time = 3 },
    .{ .char = 'F', .links = down | right, .time = 5 },
    .{ .char = '7', .links = down | left, .time = 7 },
    .{ .char = 'L', .links = up | right, .time = 11 },
    .{ .char = 'J', .links = up | left, .time = 13 },
};

/// A set of shapes, with one bit per entry of `shapes`.
const Set = u8;
const any: Set = (1 << shapes.len) - 1;
const none: Set = 0;

/// For each side, the shapes that connect to it.
const linking: [4]Set = blk: {
    var sets: [4]Set = @splat(none);
    for (&sets, 0..) |*set, side| {
        for (shapes, 0..) |shape, index| {
            if (shape.links & (1 << side) != 0) set.* |= 1 << index;
        }
    }
    break :blk sets;
};

/// A position on the board.
const Tile = struct {
    row: i32,
    col: i32,

    fn toward(tile: Tile, side: usize) Tile {
        return .{ .row = tile.row + sides[side][0], .col = tile.col + sides[side][1] };
    }
};

/// Tiles joined into strands, as a union-find over their indexes.
const Strands = struct {
    parent: []u32,
    count: usize,

    /// Every index starts out as a strand of its own.
    fn init(gpa: Allocator, size: usize) !Strands {
        const parent = try gpa.alloc(u32, size);
        for (parent, 0..) |*slot, index| slot.* = @intCast(index);
        return .{ .parent = parent, .count = size };
    }

    fn find(strands: *Strands, index: usize) u32 {
        var root = strands.parent[index];
        while (strands.parent[root] != root) root = strands.parent[root];
        var at = index;
        while (strands.parent[at] != root) {
            const next = strands.parent[at];
            strands.parent[at] = root;
            at = next;
        }
        return root;
    }

    /// False when the two were in one strand already.
    fn join(strands: *Strands, a: usize, b: usize) bool {
        const one = strands.find(a);
        const other = strands.find(b);
        if (one == other) return false;
        strands.parent[one] = other;
        strands.count -= 1;
        return true;
    }

    fn connected(strands: *Strands, a: usize, b: usize) bool {
        return strands.find(a) == strands.find(b);
    }
};

/// The mainboard as a grid of the shapes each tile can still be: one shape for a known trace, all six for a damaged
/// one, none for an obstruction.
const Mainboard = struct {
    arena: Allocator,
    options: []Set,
    rows: i32,
    cols: i32,

    fn parse(arena: Allocator, input: []const u8) !Mainboard {
        var rows: i32 = 0;
        var cols: i32 = 0;
        var options: std.ArrayList(Set) = .empty;
        var lines = std.mem.tokenizeAny(u8, input, "\r\n");
        while (lines.next()) |line| : (rows += 1) {
            if (rows == 0) cols = @intCast(line.len);
            if (line.len != cols) return error.RaggedBoard;
            for (line) |char| try options.append(arena, read(char));
        }
        return .{ .arena = arena, .options = options.items, .rows = rows, .cols = cols };
    }

    fn read(char: u8) Set {
        if (char == '.') return any;
        for (shapes, 0..) |shape, index| {
            if (shape.char == char) return @as(Set, 1) << @intCast(index);
        }
        return none;
    }

    /// Part one: deduces as much as the neighbours tell.
    fn repair(board: *Mainboard) !void {
        var pending = try board.tiles();
        if (!try board.settle(&pending)) return error.NoShapeFits;
    }

    /// Part two: the one way to fill in every trace so that they all form a single closed loop.
    ///
    /// Ruling out the connections that would close a loop too early settles most of the board. Where it leaves a
    /// choice, a tile is tried as each of its shapes on a copy of the board until one works out.
    fn complete(board: *Mainboard) !void {
        var pending = try board.tiles();
        const done = try board.solve(&pending) orelse return error.NoSingleLoopFits;
        board.options = done.options;
    }

    fn solve(board: *Mainboard, pending: *std.ArrayList(Tile)) !?Mainboard {
        if (!try board.settleAsLoop(pending)) return null;
        const tile = board.undecided() orelse return board.*;

        for (0..shapes.len) |index| {
            const shape = @as(Set, 1) << @intCast(index);
            if (board.at(tile).* & shape == 0) continue;
            var trial = try board.copy();
            trial.at(tile).* = shape;
            var around: std.ArrayList(Tile) = .empty;
            try trial.addAround(&around, tile);
            try around.append(board.arena, tile);
            if (try trial.solve(&around)) |done| return done;
        }
        return null;
    }

    /// Looks at the pending tiles, and at the neighbours of every tile whose shapes shrink, since those may now learn
    /// something too, until nothing changes. False when a tile is left with no shape.
    fn settle(board: *Mainboard, pending: *std.ArrayList(Tile)) !bool {
        while (pending.pop()) |tile| {
            const before = board.at(tile).*;
            const after = board.narrow(tile);
            if (after == before) continue;
            if (after == none) return false;
            board.at(tile).* = after;
            try board.addAround(pending, tile);
        }
        return true;
    }

    /// The shapes of the tile that its neighbours allow. Towards a neighbour whose every shape reaches back the tile
    /// must connect; towards one with no shape reaching back (an obstruction and the edge of the board among them) it
    /// cannot.
    fn narrow(board: *Mainboard, tile: Tile) Set {
        var set = board.at(tile).*;
        for (0..sides.len) |side| {
            const theirs = board.shapesAt(tile.toward(side));
            const reaching = theirs & linking[(side + 2) % 4];
            if (reaching == none) {
                set &= any ^ linking[side];
            } else if (reaching == theirs) {
                set &= linking[side];
            }
        }
        return set;
    }

    /// `settle`, taking turns with `cutEarlyLoops` until neither finds more.
    fn settleAsLoop(board: *Mainboard, pending: *std.ArrayList(Tile)) !bool {
        while (pending.items.len > 0) {
            if (!try board.settle(pending)) return false;
            pending.* = try board.cutEarlyLoops() orelse return false;
        }
        return true;
    }

    /// Joins the tiles along the connections that are certain into strands. An open connection between the two ends
    /// of one strand would close a loop that leaves other tiles out, so it is ruled out, unless the strand already
    /// holds every tile. Answers the tiles this changed, or null when a loop that leaves tiles out is already closed.
    fn cutEarlyLoops(board: *Mainboard) !?std.ArrayList(Tile) {
        const Open = struct { tile: Tile, side: usize };
        var strands: Strands = try .init(board.arena, board.options.len);
        var open: std.ArrayList(Open) = .empty;
        var closed = false;

        for (board.options, 0..) |set, index| {
            if (set == none) {
                strands.count -= 1; // an obstruction is no strand
                continue;
            }
            const tile = board.tileAt(index);
            for ([_]usize{ 1, 2 }) |side| { // right and down: each connection once
                const links = set & linking[side];
                if (links == none) continue;
                if (links != set) {
                    try open.append(board.arena, .{ .tile = tile, .side = side });
                } else if (!strands.join(index, board.indexOf(tile.toward(side)))) {
                    closed = true;
                }
            }
        }
        if (closed and strands.count > 1) return null;

        var changed: std.ArrayList(Tile) = .empty;
        if (strands.count == 1) return changed;
        for (open.items) |connection| {
            const tile = connection.tile;
            const near = tile.toward(connection.side);
            if (!strands.connected(board.indexOf(tile), board.indexOf(near))) continue;
            board.at(tile).* &= any ^ linking[connection.side];
            if (board.at(tile).* == none) return null;
            try changed.append(board.arena, tile);
            try changed.append(board.arena, near);
        }
        return changed;
    }

    /// The time to print every trace that is down to one shape.
    fn printTime(board: Mainboard) u64 {
        var total: u64 = 0;
        for (board.options, 0..) |set, index| {
            const shape = known(set) orelse continue;
            const tile = board.tileAt(index);
            total += shape.time * @as(u64, @intCast(1 + tile.row + 1000 * tile.col));
        }
        return total;
    }

    fn copy(board: Mainboard) !Mainboard {
        var trial = board;
        trial.options = try board.arena.dupe(Set, board.options);
        return trial;
    }

    /// Every position on the board.
    fn tiles(board: Mainboard) !std.ArrayList(Tile) {
        var all: std.ArrayList(Tile) = .empty;
        for (0..board.options.len) |index| try all.append(board.arena, board.tileAt(index));
        return all;
    }

    /// Adds the positions next to this one that are on the board.
    fn addAround(board: Mainboard, list: *std.ArrayList(Tile), tile: Tile) !void {
        for (0..sides.len) |side| {
            const near = tile.toward(side);
            if (board.inBounds(near)) try list.append(board.arena, near);
        }
    }

    /// A tile that can still be several shapes, one with the fewest, or null when every tile is settled.
    fn undecided(board: Mainboard) ?Tile {
        var best: ?Tile = null;
        var fewest: usize = shapes.len + 1;
        for (board.options, 0..) |set, index| {
            const count = @popCount(set);
            if (count > 1 and count < fewest) {
                best = board.tileAt(index);
                fewest = count;
            }
        }
        return best;
    }

    fn shapesAt(board: Mainboard, tile: Tile) Set {
        return if (board.inBounds(tile)) board.options[board.indexOf(tile)] else none;
    }

    fn inBounds(board: Mainboard, tile: Tile) bool {
        return tile.row >= 0 and tile.row < board.rows and tile.col >= 0 and tile.col < board.cols;
    }

    fn at(board: Mainboard, tile: Tile) *Set {
        return &board.options[board.indexOf(tile)];
    }

    fn indexOf(board: Mainboard, tile: Tile) usize {
        return @intCast(tile.row * board.cols + tile.col);
    }

    fn tileAt(board: Mainboard, index: usize) Tile {
        const cols: usize = @intCast(board.cols);
        return .{ .row = @intCast(index / cols), .col = @intCast(index % cols) };
    }

    /// The shape of a set that holds exactly one.
    fn known(set: Set) ?Shape {
        for (shapes, 0..) |shape, index| {
            if (set == @as(Set, 1) << @intCast(index)) return shape;
        }
        return null;
    }
};

fn partOne(arena: Allocator, input: []const u8) !u64 {
    var board = try Mainboard.parse(arena, input);
    try board.repair();
    return board.printTime();
}

fn partTwo(arena: Allocator, input: []const u8) !u64 {
    var board = try Mainboard.parse(arena, input);
    try board.complete();
    return board.printTime();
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
    \\...#..
    \\......
    \\F...F.
    \\L..7..
    \\......
    \\...#..
    \\
;

const ring =
    \\F-7
    \\|#|
    \\L-J
    \\
;

test "the shapes that connect to each side" {
    try std.testing.expectEqual(@as(Set, 0b110001), linking[0]); // up: | L J
    try std.testing.expectEqual(@as(Set, 0b010110), linking[1]); // right: - F L
    try std.testing.expectEqual(@as(Set, 0b001101), linking[2]); // down: | F 7
    try std.testing.expectEqual(@as(Set, 0b101010), linking[3]); // left: - 7 J
}

test "what the neighbours tell of the sample" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(290521, try partOne(arena.allocator(), example));
}

test "the single loop of the sample" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(662985, try partTwo(arena.allocator(), example));
}

test "a board with nothing to repair" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(50104, try partOne(arena.allocator(), ring));
    try std.testing.expectEqual(50104, try partTwo(arena.allocator(), ring));
}

test "a board no single loop fits" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    // Two rings side by side can never be one loop.
    const rings = "F7F7\nLJLJ\n";
    try std.testing.expectError(error.NoSingleLoopFits, partTwo(arena.allocator(), rings));
}
