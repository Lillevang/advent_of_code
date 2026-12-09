const std = @import("std");

const Allocator = std.mem.Allocator;

/// An exact fraction, kept in lowest terms with the sign on top. Arithmetic fails rather than wrap around.
const Fraction = struct {
    top: i128,
    bottom: i128 = 1,

    const zero: Fraction = .{ .top = 0 };
    const one: Fraction = .{ .top = 1 };
    const half: Fraction = .{ .top = 1, .bottom = 2 };

    fn init(top: i128, bottom: i128) !Fraction {
        if (bottom == 0) return error.DivisionByZero;
        var shared = top;
        var rest = bottom;
        while (rest != 0) {
            const next = @rem(shared, rest);
            shared = rest;
            rest = next;
        }
        if ((shared < 0) != (bottom < 0)) shared = -shared;
        return .{ .top = @divExact(top, shared), .bottom = @divExact(bottom, shared) };
    }

    fn minus(a: Fraction, b: Fraction) !Fraction {
        const top = try std.math.sub(i128, try std.math.mul(i128, a.top, b.bottom), try std.math.mul(i128, b.top, a.bottom));
        return init(top, try std.math.mul(i128, a.bottom, b.bottom));
    }

    fn times(a: Fraction, b: Fraction) !Fraction {
        return init(try std.math.mul(i128, a.top, b.top), try std.math.mul(i128, a.bottom, b.bottom));
    }

    fn over(a: Fraction, b: Fraction) !Fraction {
        return init(try std.math.mul(i128, a.top, b.bottom), try std.math.mul(i128, a.bottom, b.top));
    }

    pub fn format(fraction: Fraction, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("{d}", .{fraction.top});
        if (fraction.bottom != 1) try writer.print("/{d}", .{fraction.bottom});
    }
};

/// A place on the map.
const Spot = struct {
    x: Fraction,
    y: Fraction,

    pub fn format(spot: Spot, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("{f},{f}", .{ spot.x, spot.y });
    }
};

/// One line of the note in the hat, as an equation: so many times each location, added up, comes to the spot x,y.
/// Locations go by their number in the note.
const Equation = struct {
    times: std.AutoArrayHashMapUnmanaged(u32, Fraction) = .empty,
    x: Fraction = .zero,
    y: Fraction = .zero,

    /// A location on its own, coming to `spot` (`123,456` or `-2,+8`).
    fn of(arena: Allocator, location: u32, spot: []const u8) !Equation {
        const comma = std.mem.indexOfScalar(u8, spot, ',') orelse return error.MissingComma;
        var equation: Equation = .{
            .x = .{ .top = try std.fmt.parseInt(i64, spot[0..comma], 10) },
            .y = .{ .top = try std.fmt.parseInt(i64, spot[comma + 1 ..], 10) },
        };
        try equation.times.put(arena, location, .one);
        return equation;
    }

    /// Takes `factor` times `other` away from both sides. A location that cancels out is dropped.
    fn subtract(equation: *Equation, arena: Allocator, other: Equation, factor: Fraction) !void {
        for (other.times.keys(), other.times.values()) |location, count| {
            const before = equation.times.get(location) orelse Fraction.zero;
            const rest = try before.minus(try count.times(factor));
            if (rest.top == 0) {
                _ = equation.times.orderedRemove(location);
            } else {
                try equation.times.put(arena, location, rest);
            }
        }
        equation.x = try equation.x.minus(try other.x.times(factor));
        equation.y = try equation.y.minus(try other.y.times(factor));
    }
};

const Note = struct {
    arena: Allocator,
    /// The names of the locations; a location's number is where its name is in here.
    names: std.StringArrayHashMapUnmanaged(void) = .empty,
    solved: std.AutoHashMapUnmanaged(u32, Equation) = .empty,

    fn parse(arena: Allocator, input: []const u8) !Note {
        var note: Note = .{ .arena = arena };
        var lines = std.mem.tokenizeAny(u8, input, "\r\n");
        while (lines.next()) |line| try note.read(line);
        return note;
    }

    fn location(note: *Note, name: []const u8) !u32 {
        return @intCast((try note.names.getOrPut(note.arena, name)).index);
    }

    fn on(note: *Note, name: []const u8, spot: []const u8) !Equation {
        return Equation.of(note.arena, try note.location(name), spot);
    }

    fn equation(note: *Note, line: []const u8) !Equation {
        var words: [6][]const u8 = undefined;
        var count: usize = 0;
        var parts = std.mem.tokenizeScalar(u8, line, ' ');
        while (parts.next()) |word| : (count += 1) {
            if (count == words.len) return error.UnknownLine;
            words[count] = word;
        }
        if (count < 4) return error.UnknownLine;

        if (std.mem.eql(u8, words[2], "at")) return note.on(words[0], words[3]);
        if (std.mem.eql(u8, words[2], "between") and count == 6) {
            var result = try note.on(words[0], "0,0");
            try result.subtract(note.arena, try note.on(words[3], "0,0"), .half);
            try result.subtract(note.arena, try note.on(words[5], "0,0"), .half);
            return result;
        }
        if (count != 5) return error.UnknownLine;
        var result = try note.on(words[0], words[2]);
        try result.subtract(note.arena, try note.on(words[4], "0,0"), .one);
        return result;
    }

    /// Takes in one more line of the note.
    fn read(note: *Note, line: []const u8) !void {
        var rest = try note.equation(line);
        try note.reduce(&rest);
        if (rest.times.count() == 0) return;
        // Both sides divided by how many times the first location is left.
        var alone: Equation = .{};
        const share = try (Fraction{ .top = -1 }).over(rest.times.values()[0]);
        try alone.subtract(note.arena, rest, share);
        try note.solved.put(note.arena, rest.times.keys()[0], alone);
    }

    /// Takes every solved location out of the equation.
    fn reduce(note: *Note, rest: *Equation) !void {
        while (true) {
            const known = for (rest.times.keys()) |candidate| {
                if (note.solved.contains(candidate)) break candidate;
            } else return;
            try rest.subtract(note.arena, note.solved.get(known).?, rest.times.get(known).?);
        }
    }

    fn locate(note: *Note, name: []const u8) !Spot {
        var rest = try note.on(name, "0,0");
        try note.reduce(&rest);
        if (rest.times.count() != 0) return error.NotInTheNote;
        return .{ .x = try Fraction.zero.minus(rest.x), .y = try Fraction.zero.minus(rest.y) };
    }
};

fn partOne(arena: Allocator, input: []const u8) !Spot {
    var note = try Note.parse(arena, input);
    return note.locate("SHOVEL");
}

/// No line says where X is; it only turns up in where other locations are.
fn partTwo(arena: Allocator, input: []const u8) !Spot {
    var note = try Note.parse(arena, input);
    return note.locate("X");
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

    if (!std.mem.eql(u8, which, "2")) try stdout.print("{f}\n", .{try partOne(arena, input)});
    if (!std.mem.eql(u8, which, "1")) try stdout.print("{f}\n", .{try partTwo(arena, input)});
    try stdout.flush();
}

const example =
    \\A is at 10606,13707
    \\B is +17,-161 from A
    \\C is -91,+60 from D
    \\E is at 10379,13888
    \\G is +0,-0 from H
    \\SHOVEL is between F and C
    \\F is at 9960,13817
    \\D is between E and B
    \\
;

fn expectSpot(expected: []const u8, spot: Spot) !void {
    var shown: [64]u8 = undefined;
    try std.testing.expectEqualStrings(expected, try std.fmt.bufPrint(&shown, "{f}", .{spot}));
}

test "fractions stay in lowest terms with the sign on top" {
    try std.testing.expectEqual(Fraction{ .top = -1, .bottom = 2 }, try Fraction.init(3, -6));
    try std.testing.expectEqual(Fraction{ .top = 1, .bottom = 6 }, try Fraction.half.minus(try Fraction.init(1, 3)));
    try std.testing.expectEqual(Fraction{ .top = 3, .bottom = 2 }, try Fraction.half.over(try Fraction.init(1, 3)));
    try std.testing.expectError(error.DivisionByZero, Fraction.one.over(.zero));
}

test "the shovel of the sample" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try expectSpot("10185,13797", try partOne(arena.allocator(), example));
}

test "a location the lines only tie to others" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    // X is never said to be anywhere: it follows from P being halfway between X and Q.
    const lines = "P is between X and Q\nP is at 10,20\nQ is +3,-4 from P\n";
    try expectSpot("7,24", try partTwo(arena.allocator(), lines));
}

test "a location the note leaves open" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectError(error.NotInTheNote, partTwo(arena.allocator(), example));
}
