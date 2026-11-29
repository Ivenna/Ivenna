const std = @import("std");
const Model = @import("agent_contracts").Model;
const Engine = @import("engine.zig").Engine;
const Input = @import("input.zig");
const Context = @import("context.zig").Context;
const Allocator = std.mem.Allocator;

pub const Rejection = union(enum) {
    empty_note,
    unexpected_tool_call,
    too_large: Model.Limit,

    fn feedback(self: Rejection) []const u8 {
        return switch (self) {
            .empty_note => "Write the note itself in the reply text.",
            .unexpected_tool_call => "Tools are unavailable in this request. Return your note as text.",
            .too_large => "Write a shorter note to leave room for your next turn.",
        };
    }

    pub fn interruption(self: Rejection, focus_id: []const u8) []const u8 {
        return switch (self) {
            .empty_note => "The continuity request returned no text.",
            .unexpected_tool_call => "The continuity request returned a tool call.",
            .too_large => |limit| Engine.reportRequestLimit(focus_id, "request with the proposed continuity record", limit),
        };
    }
};

pub const Result = union(enum) {
    continuity: Input.Continuity,
    rejected: Rejection,
    interrupted: []const u8,
};

/// Ask the focus what to carry forward from the selected history. The kernel
/// checks whether ordinary work can resume with the proposed note.
pub fn requestNote(engine: *Engine, arena: Allocator, context: *const Context, snapshot: Input.Snapshot, scope: Context.CompactionScope, previous: ?Rejection, retry: Engine.Retry) !Result {
    const task = comptime std.mem.trimEnd(u8, @embedFile("continuity.md"), "\r\n");
    const instructions = if (previous) |reason|
        try std.fmt.allocPrint(arena, "{s}\n\n{s}", .{ task, reason.feedback() })
    else
        task;
    const history = try context.continuityRequest(arena, snapshot, instructions, scope);
    const request: Model.Request = .{
        .history = history,
        .tools = &.{},
        .reasoning_effort = engine.reasoning.compaction,
    };
    while ((try engine.model.measure(arena, request)).violation) |limit| {
        if (!try Context.omitCompactionMedia(arena, history, limit.kind))
            return .{ .interrupted = Engine.reportRequestLimit(context.focus_id, "continuity request", limit) };
    }
    var inference = switch (try engine.infer(context.focus_id, request, retry)) {
        .ready => |result| result,
        .interrupted => |reason| return .{ .interrupted = reason },
    };
    defer inference.deinit();
    const response = inference.response;
    if (response.calls.len != 0) return .{ .rejected = .unexpected_tool_call };
    const text = response.text orelse "";
    if (std.mem.trim(u8, text, &std.ascii.whitespace).len == 0) return .{ .rejected = .empty_note };
    return .{ .continuity = .{
        .focus_id = context.focus_id,
        .observed_at_unix_ms = snapshot.current.observed_at_unix_ms,
        .text = try arena.dupe(u8, text),
        .state = snapshot.state,
    } };
}
