const std = @import("std");

const Allocator = std.mem.Allocator;

/// Whether `slots.len` instructions, repeated, can reproduce every legible colour of the barcode.
///
/// Position i is printed by instruction i % period, so every legible position pins its instruction to its colour.
/// The period works as long as no instruction is pinned to two different colours.
fn printable(barcode: []const u8, slots: []u8) bool {
    @memset(slots, '?');
    for (barcode, 0..) |colour, position| {
        if (colour == '?') continue;
        const slot = &slots[position % slots.len];
        if (slot.* == '?') slot.* = colour;
        if (slot.* != colour) return false;
    }
    return true;
}

/// The fewest instructions that print the barcode. The whole barcode is always printable, so the search ends there
/// at the latest.
fn fewestInstructions(gpa: Allocator, barcode: []const u8) !u64 {
    const slots = try gpa.alloc(u8, barcode.len);
    defer gpa.free(slots);
    for (1..barcode.len) |period| {
        if (printable(barcode, slots[0..period])) return period;
    }
    return barcode.len;
}

fn barcodes(input: []const u8) std.mem.TokenIterator(u8, .any) {
    return std.mem.tokenizeAny(u8, input, " \t\r\n");
}

fn partOne(gpa: Allocator, input: []const u8) !u64 {
    var total: u64 = 0;
    var lines = barcodes(input);
    while (lines.next()) |barcode| total += try fewestInstructions(gpa, barcode);
    return total;
}

/// The newlines were never there: the document is one long barcode.
fn partTwo(gpa: Allocator, input: []const u8) !u64 {
    var joined: std.ArrayList(u8) = .empty;
    defer joined.deinit(gpa);
    var lines = barcodes(input);
    while (lines.next()) |barcode| try joined.appendSlice(gpa, barcode);
    return fewestInstructions(gpa, joined.items);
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

test "each barcode from the example" {
    const gpa = std.testing.allocator;
    try std.testing.expectEqual(3, try fewestInstructions(gpa, "rgbrgbrgbr"));
    try std.testing.expectEqual(2, try fewestInstructions(gpa, "?rv"));
    try std.testing.expectEqual(5, try fewestInstructions(gpa, "o??v???y"));
    try std.testing.expectEqual(4, try fewestInstructions(gpa, "??bg?v??"));
    try std.testing.expectEqual(1, try fewestInstructions(gpa, "??b?????"));
    try std.testing.expectEqual(1, try fewestInstructions(gpa, "???"));
}

test "barcodes are added up" {
    const example = "rgbrgbrgbr\n?rv\no??v???y\n??bg?v??\n??b?????\n???\n";
    try std.testing.expectEqual(16, try partOne(std.testing.allocator, example));
}

test "the document as one barcode" {
    const example = "rro??\n?g\n?g???\n??r?????\n??g?\n??\nyy?v?o\n???v\nb?g??\n?y??v?or\n????r?o\n??\n?????\n?r??v?r\n";
    try std.testing.expectEqual(16, try partTwo(std.testing.allocator, example));
}

test "a barcode that cannot be shortened needs all of itself" {
    try std.testing.expectEqual(3, try fewestInstructions(std.testing.allocator, "rrg"));
}
