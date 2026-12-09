const std = @import("std");

const Allocator = std.mem.Allocator;

const shift: u64 = 100_000_000_000_000;

const Recipe = struct {
    seed: []const u8,
    start: u64,
    length: u64,

    fn parse(input: []const u8) !Recipe {
        var values: [3][]const u8 = undefined;
        var lines = std.mem.tokenizeAny(u8, input, "\r\n");
        for (&values) |*value| {
            const line = lines.next() orelse return error.MissingLine;
            const colon = std.mem.indexOfScalar(u8, line, ':') orelse return error.MissingColon;
            value.* = std.mem.trim(u8, line[colon + 1 ..], " ");
        }
        return .{
            .seed = values[0],
            .start = try std.fmt.parseInt(u64, values[1], 10),
            .length = try std.fmt.parseInt(u64, values[2], 10),
        };
    }

    fn password(recipe: Recipe, gpa: Allocator) ![]u8 {
        const letters = try gpa.alloc(u8, recipe.length);
        for (letters, recipe.start - 1..) |*slot, index| slot.* = recipe.letter(index);
        return letters;
    }

    fn letter(recipe: Recipe, index: u64) u8 {
        var at = index;
        while (at >= recipe.seed.len) at = recipe.source(at);
        return recipe.seed[at];
    }

    fn source(recipe: Recipe, index: u64) u64 {
        const past = index - recipe.seed.len;
        const step = stepWriting(past);
        return 2 * step - 2 - (past - step * (step - 1) / 2);
    }

    fn stepWriting(past: u64) u64 {
        var step: u64 = std.math.sqrt(past * 2);
        while (step * (step + 1) / 2 <= past) step += 1;
        while (step > 1 and step * (step - 1) / 2 > past) step -= 1;
        return step;
    }
};

fn partOne(gpa: Allocator, input: []const u8) ![]u8 {
    const recipe = try Recipe.parse(input);
    return recipe.password(gpa);
}

fn partTwo(gpa: Allocator, input: []const u8) ![]u8 {
    var recipe = try Recipe.parse(input);
    recipe.start += shift;
    return recipe.password(gpa);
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

    if (!std.mem.eql(u8, which, "2")) try stdout.print("{s}\n", .{try partOne(arena, input)});
    if (!std.mem.eql(u8, which, "1")) try stdout.print("{s}\n", .{try partTwo(arena, input)});
    try stdout.flush();
}

const example = "Seed: abcde\nPassword start: 60\nPassword length: 8\n";

test "the string after eleven steps" {
    const recipe: Recipe = .{ .seed = "abcde", .start = 1, .length = 71 };
    const grown = try recipe.password(std.testing.allocator);
    defer std.testing.allocator.free(grown);
    try std.testing.expectEqualStrings("abcdeacbedccaedebcaecdebcaaccdebcdeaccdebbedeaccdeacbedeaccdceacbedeacc", grown);
}

test "the password in the grown string" {
    const password = try partOne(std.testing.allocator, example);
    defer std.testing.allocator.free(password);
    try std.testing.expectEqualStrings("dceacbed", password);
}

test "the password far further on" {
    const password = try partTwo(std.testing.allocator, example);
    defer std.testing.allocator.free(password);
    try std.testing.expectEqualStrings("edebcaac", password);
}
