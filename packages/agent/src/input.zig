const std = @import("std");
const yaml = @import("yaml");
const contracts = @import("agent_contracts");
const Allocator = std.mem.Allocator;
const IncomingMessage = contracts.Communication.IncomingMessage;
const Time = @import("time.zig");

pub const Role = enum { core, activity };

pub const Assignment = struct {
    task: []const u8,
};

pub const ActivityMessage = struct {
    text: []const u8,
    observed_at_unix_ms: i64,

    pub fn jsonStringify(self: ActivityMessage, writer: anytype) !void {
        try writer.write(.{ .text = self.text, .observed_at = Time.Instant{ .unix_ms = self.observed_at_unix_ms } });
    }
};

pub const ActivityReport = struct {
    from_focus: []const u8,
    messages: []const ActivityMessage,
    ended_at_unix_ms: ?i64,

    pub fn jsonStringify(self: ActivityReport, writer: anytype) !void {
        try writer.beginObject();
        try writer.objectField("from_focus");
        try writer.write(self.from_focus);
        if (self.messages.len != 0) {
            try writer.objectField("messages");
            try writer.write(self.messages);
        }
        if (self.ended_at_unix_ms) |at| {
            try writer.objectField("ended_at");
            try writer.write(Time.Instant{ .unix_ms = at });
        }
        try writer.endObject();
    }
};

pub const Continuity = struct {
    focus_id: []const u8,
    observed_at_unix_ms: i64,
    text: []const u8,
    state: State,

    pub fn jsonStringify(self: Continuity, writer: anytype) !void {
        try writer.beginObject();
        try writer.objectField("focus_id");
        try writer.write(self.focus_id);
        try writer.objectField("observed_at");
        try writer.write(Time.Instant{ .unix_ms = self.observed_at_unix_ms });
        try writer.objectField("text");
        try writer.write(self.text);
        if (!self.state.isEmpty()) {
            try writer.objectField("state");
            try writer.write(self.state);
        }
        try writer.endObject();
    }
};

pub const Startup = struct {
    observed_at_unix_ms: i64,
    correspondents: ?[]const []const u8 = null,

    pub fn jsonStringify(self: Startup, writer: anytype) !void {
        try writer.beginObject();
        try writer.objectField("observed_at");
        try writer.write(Time.Instant{ .unix_ms = self.observed_at_unix_ms });
        if (self.correspondents) |ids| {
            try writer.objectField("correspondents");
            try writer.write(ids);
        }
        try writer.endObject();
    }
};

pub const FocusMessage = struct {
    from_focus: []const u8,
    observed_at_unix_ms: i64,
    text: []const u8,

    pub fn jsonStringify(self: FocusMessage, writer: anytype) !void {
        try writer.write(.{ .from_focus = self.from_focus, .observed_at = Time.Instant{ .unix_ms = self.observed_at_unix_ms }, .text = self.text });
    }
};

pub const FocusInterrupted = struct {
    focus_id: []const u8,
    observed_at_unix_ms: i64,
    reason: []const u8,

    pub fn jsonStringify(self: FocusInterrupted, writer: anytype) !void {
        try writer.write(.{ .focus_id = self.focus_id, .observed_at = Time.Instant{ .unix_ms = self.observed_at_unix_ms }, .reason = self.reason });
    }
};

pub const CallbackSource = union(enum) {
    /// Retained observations and continuity samples may refer to old wakeups.
    wakeup,
    host: struct { command_id: []const u8 },

    fn clone(self: CallbackSource, a: Allocator) !CallbackSource {
        return switch (self) {
            .wakeup => .wakeup,
            .host => |host| .{ .host = .{ .command_id = try a.dupe(u8, host.command_id) } },
        };
    }
};

pub const PendingCallback = struct {
    callback_id: []const u8,
    source: CallbackSource,
    scheduled_for_unix_ms: ?i64 = null,

    pub fn jsonStringify(self: PendingCallback, writer: anytype) !void {
        try writer.beginObject();
        try writeCallbackFields(writer, self.callback_id, self.source, self.scheduled_for_unix_ms);
        try writer.endObject();
    }
};

pub const Callback = struct {
    callback_id: []const u8,
    source: CallbackSource,
    observed_at_unix_ms: i64,
    text: []const u8,
    scheduled_for_unix_ms: ?i64 = null,

    pub fn jsonStringify(self: Callback, writer: anytype) !void {
        try writer.beginObject();
        try writeCallbackFields(writer, self.callback_id, self.source, self.scheduled_for_unix_ms);
        try writer.objectField("observed_at");
        try writer.write(Time.Instant{ .unix_ms = self.observed_at_unix_ms });
        try writer.objectField("text");
        try writer.write(self.text);
        try writer.endObject();
    }
};

fn writeCallbackFields(writer: anytype, id: []const u8, source: CallbackSource, scheduled_for: ?i64) !void {
    try writer.objectField("callback_id");
    try writer.write(id);
    try writer.objectField("source");
    try writer.write(source);
    if (scheduled_for) |time| {
        try writer.objectField("scheduled_for");
        try writer.write(Time.Instant{ .unix_ms = time });
    }
}

pub const SubscriptionReport = struct {
    subscription_id: []const u8,
    text: []const u8,
    observed_at_unix_ms: i64,
    source_time_unix_ms: ?i64,

    pub fn jsonStringify(self: SubscriptionReport, writer: anytype) !void {
        try writer.beginObject();
        try writer.objectField("subscription_id");
        try writer.write(self.subscription_id);
        try writer.objectField("observed_at");
        try writer.write(Time.Instant{ .unix_ms = self.observed_at_unix_ms });
        if (self.source_time_unix_ms) |time| {
            try writer.objectField("source_time");
            try writer.write(Time.Instant{ .unix_ms = time });
        }
        try writer.objectField("text");
        try writer.write(self.text);
        try writer.endObject();
    }
};

/// Identity, observation time, and any connection status for an inference.
pub const Current = struct {
    focus_id: []const u8,
    role: Role,
    observed_at_unix_ms: i64,
    channels_without_receivers: []const []const u8 = &.{},
    subscriptions_without_listeners: []const []const u8 = &.{},

    pub fn jsonStringify(self: Current, writer: anytype) !void {
        const role: []const u8 = switch (self.role) {
            .core => "main",
            .activity => "activity",
        };
        try writer.beginObject();
        try writer.objectField("focus_id");
        try writer.write(self.focus_id);
        try writer.objectField("role");
        try writer.write(role);
        try writer.objectField("observed_at");
        try writer.write(Time.Instant{ .unix_ms = self.observed_at_unix_ms });
        if (self.channels_without_receivers.len != 0) {
            try writer.objectField("channels_without_receivers");
            try writer.write(self.channels_without_receivers);
        }
        if (self.subscriptions_without_listeners.len != 0) {
            try writer.objectField("subscriptions_without_listeners");
            try writer.write(self.subscriptions_without_listeners);
        }
        try writer.endObject();
    }
};

/// Focus identity, time, and runtime references sampled together for the continuity note.
pub const Snapshot = struct {
    current: Current,
    state: State,
};

pub const SampledChannel = struct {
    channel_id: []const u8,
    description: ?[]const u8 = null,
};

pub const SampledSubscription = struct {
    subscription_id: []const u8,
    listener: ?[]const u8 = null,
};

/// Facts sampled for compaction and carried alongside the focus's note.
pub const State = struct {
    activities: []const []const u8,
    callbacks: []const PendingCallback,
    subscription_registrations: []const SampledSubscription = &.{},
    channel_registrations: []const SampledChannel = &.{},
    correspondents: ?[]const []const u8 = null,
    pub fn isEmpty(self: State) bool {
        return self.activities.len == 0 and self.callbacks.len == 0 and self.subscription_registrations.len == 0 and
            self.channel_registrations.len == 0 and self.correspondents == null;
    }

    pub fn jsonStringify(self: State, writer: anytype) !void {
        try writer.beginObject();
        if (self.activities.len != 0) {
            try writer.objectField("activities");
            try writer.write(self.activities);
        }
        if (self.callbacks.len != 0) {
            try writer.objectField("callbacks");
            try writer.write(self.callbacks);
        }
        if (self.subscription_registrations.len != 0) {
            try writer.objectField("subscriptions");
            try writer.write(self.subscription_registrations);
        }
        if (self.channel_registrations.len != 0) {
            try writer.objectField("channels");
            try writer.write(self.channel_registrations);
        }
        if (self.correspondents) |ids| {
            try writer.objectField("correspondents");
            try writer.write(ids);
        }
        try writer.endObject();
    }
};

fn cloneState(a: Allocator, state: State) !State {
    const subscriptions = try a.alloc(SampledSubscription, state.subscription_registrations.len);
    for (state.subscription_registrations, subscriptions) |source, *item| item.* = .{
        .subscription_id = try a.dupe(u8, source.subscription_id),
        .listener = if (source.listener) |text| try a.dupe(u8, text) else null,
    };
    const channels = try a.alloc(SampledChannel, state.channel_registrations.len);
    for (state.channel_registrations, channels) |source, *item| item.* = .{
        .channel_id = try a.dupe(u8, source.channel_id),
        .description = if (source.description) |text| try a.dupe(u8, text) else null,
    };
    return .{
        .activities = try cloneIds(a, state.activities),
        .callbacks = try cloneCallbacks(a, state.callbacks),
        .subscription_registrations = subscriptions,
        .channel_registrations = channels,
        .correspondents = if (state.correspondents) |ids| try cloneIds(a, ids) else null,
    };
}

fn cloneCallbacks(a: Allocator, values: []const PendingCallback) ![]const PendingCallback {
    const owned = try a.dupe(PendingCallback, values);
    for (owned) |*callback| {
        callback.callback_id = try a.dupe(u8, callback.callback_id);
        callback.source = try callback.source.clone(a);
    }
    return owned;
}

fn cloneIds(a: Allocator, values: []const []const u8) ![]const []const u8 {
    const owned = try a.alloc([]const u8, values.len);
    for (values, owned) |value, *id| id.* = try a.dupe(u8, value);
    return owned;
}

pub const Event = union(enum) {
    startup: Startup,
    input: IncomingMessage,
    assignment: Assignment,
    activity: ActivityReport,
    focus_message: FocusMessage,
    focus_interrupted: FocusInterrupted,
    callback: Callback,
    subscription: SubscriptionReport,

    pub fn jsonStringify(self: Event, writer: anytype) !void {
        try writer.beginObject();
        try writer.objectField(@tagName(self));
        switch (self) {
            .input => |message| try writer.write(.{ .from = message.from, .text = message.text, .observed_at = Time.Instant{ .unix_ms = message.observed_at_unix_ms } }),
            inline else => |payload| try writer.write(payload),
        }
        try writer.endObject();
    }
};

/// Copy retained observations without passing them through model presentation.
pub fn cloneEvents(a: Allocator, events: []const Event) ![]const Event {
    const owned = try a.alloc(Event, events.len);
    for (events, owned) |event, *copy| copy.* = try cloneEvent(a, event);
    return owned;
}

pub fn cloneEvent(a: Allocator, event: Event) !Event {
    return switch (event) {
        .startup => |startup| .{ .startup = .{
            .observed_at_unix_ms = startup.observed_at_unix_ms,
            .correspondents = if (startup.correspondents) |ids| try cloneIds(a, ids) else null,
        } },
        .input => |input| blk: {
            const from = try a.alloc([]const u8, input.from.len);
            for (input.from, from) |id, *copy| copy.* = try a.dupe(u8, id);
            break :blk .{ .input = .{ .from = from, .text = try a.dupe(u8, input.text), .observed_at_unix_ms = input.observed_at_unix_ms } };
        },
        .assignment => |assignment| .{ .assignment = .{ .task = try a.dupe(u8, assignment.task) } },
        .activity => |report| blk: {
            const messages = try a.alloc(ActivityMessage, report.messages.len);
            for (report.messages, messages) |message, *copy| copy.* = .{ .text = try a.dupe(u8, message.text), .observed_at_unix_ms = message.observed_at_unix_ms };
            break :blk .{ .activity = .{ .from_focus = try a.dupe(u8, report.from_focus), .messages = messages, .ended_at_unix_ms = report.ended_at_unix_ms } };
        },
        .focus_message => |message| .{ .focus_message = .{ .from_focus = try a.dupe(u8, message.from_focus), .observed_at_unix_ms = message.observed_at_unix_ms, .text = try a.dupe(u8, message.text) } },
        .focus_interrupted => |failure| .{ .focus_interrupted = .{
            .focus_id = try a.dupe(u8, failure.focus_id),
            .observed_at_unix_ms = failure.observed_at_unix_ms,
            .reason = try a.dupe(u8, failure.reason),
        } },
        .subscription => |report| .{ .subscription = .{
            .subscription_id = try a.dupe(u8, report.subscription_id),
            .text = try a.dupe(u8, report.text),
            .observed_at_unix_ms = report.observed_at_unix_ms,
            .source_time_unix_ms = report.source_time_unix_ms,
        } },
        .callback => |callback| .{ .callback = .{
            .callback_id = try a.dupe(u8, callback.callback_id),
            .source = try callback.source.clone(a),
            .observed_at_unix_ms = callback.observed_at_unix_ms,
            .text = try a.dupe(u8, callback.text),
            .scheduled_for_unix_ms = callback.scheduled_for_unix_ms,
        } },
    };
}

/// Group selected activity observations by their first appearance. Returned
/// arrays belong to arena; text and other event payloads borrow events.
pub fn coalesceActivityReports(arena: Allocator, events: []const Event) ![]const Event {
    const Group = struct {
        position: usize,
        from_focus: []const u8,
        messages: std.ArrayList(ActivityMessage) = .empty,
        ended_at_unix_ms: ?i64 = null,
    };
    var groups: std.ArrayList(Group) = .empty;
    var positions: std.StringHashMapUnmanaged(usize) = .empty;
    var result: std.ArrayList(Event) = .empty;
    try result.ensureTotalCapacity(arena, events.len);
    for (events) |event| switch (event) {
        .activity => |report| {
            const entry = try positions.getOrPut(arena, report.from_focus);
            const index = if (entry.found_existing) entry.value_ptr.* else new: {
                const index = groups.items.len;
                try groups.append(arena, .{ .position = result.items.len, .from_focus = report.from_focus });
                entry.value_ptr.* = index;
                result.appendAssumeCapacity(.{ .activity = report });
                break :new index;
            };
            const group = &groups.items[index];
            try group.messages.appendSlice(arena, report.messages);
            if (report.ended_at_unix_ms) |at| group.ended_at_unix_ms = at;
        },
        else => result.appendAssumeCapacity(event),
    };
    for (groups.items) |*group| result.items[group.position] = .{ .activity = .{
        .from_focus = group.from_focus,
        .messages = try group.messages.toOwnedSlice(arena),
        .ended_at_unix_ms = group.ended_at_unix_ms,
    } };
    return result.toOwnedSlice(arena);
}

pub const EventGroup = struct {
    focus_id: []const u8,
    items: []const Event,
};

/// Observations and continuity records retained in working history.
pub const Record = union(enum) {
    events: EventGroup,
    continuity: Continuity,
};

pub fn cloneRecord(a: Allocator, record: Record) !Record {
    return switch (record) {
        .events => |events| .{ .events = .{
            .focus_id = try a.dupe(u8, events.focus_id),
            .items = try cloneEvents(a, events.items),
        } },
        .continuity => |continuity| .{ .continuity = .{
            .focus_id = try a.dupe(u8, continuity.focus_id),
            .observed_at_unix_ms = continuity.observed_at_unix_ms,
            .text = try a.dupe(u8, continuity.text),
            .state = try cloneState(a, continuity.state),
        } },
    };
}

/// Identity and time with new observations or a request for a continuity note.
pub const Turn = struct {
    current: Current,
    purpose: union(enum) {
        work: []const Event,
        continuity_request: struct { instructions: []const u8, state: State, inherited_history: bool },
    },

    pub fn jsonStringify(self: Turn, writer: anytype) !void {
        try writer.beginObject();
        try writer.objectField("current");
        try writer.write(self.current);
        switch (self.purpose) {
            .work => |events| {
                if (events.len != 0) {
                    try writer.objectField("events");
                    try writer.write(events);
                }
            },
            .continuity_request => |request| {
                try writer.objectField("continuity_request");
                try writer.beginObject();
                try writer.objectField("instructions");
                try writer.write(request.instructions);
                if (request.inherited_history) {
                    try writer.objectField("inherited_history");
                    try writer.write(true);
                }
                if (!request.state.isEmpty()) {
                    try writer.objectField("state");
                    try writer.write(request.state);
                }
                try writer.endObject();
            },
        }
        try writer.endObject();
    }
};

/// Render the model-facing record as YAML. Returned bytes belong to arena.
pub fn renderRecord(arena: Allocator, record: Record) ![]const u8 {
    return render(arena, record);
}

pub fn renderTurn(arena: Allocator, turn: Turn) ![]const u8 {
    return render(arena, turn);
}

fn render(arena: Allocator, value: anytype) ![]const u8 {
    const bytes = try std.json.Stringify.valueAlloc(arena, value, .{});
    const document = try yaml.parse(arena, bytes, .{});
    var output = std.Io.Writer.Allocating.init(arena);
    defer output.deinit();
    try yaml.emit(&output.writer, document, .{});
    return output.toOwnedSlice();
}

test "current names each focus role and preserves its reference" {
    const testing = std.testing;
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    for ([_]struct { role: Role, id: []const u8, label: []const u8 }{
        .{ .role = .core, .id = "core-1", .label = "main" },
        .{ .role = .activity, .id = "review-2", .label = "activity" },
    }) |sample| {
        const a = arena.allocator();
        const rendered = try renderTurn(a, .{
            .current = .{ .focus_id = sample.id, .role = sample.role, .observed_at_unix_ms = 0 },
            .purpose = .{ .work = &.{} },
        });
        try testing.expect(std.mem.indexOf(u8, rendered, try std.fmt.allocPrint(a, "focus_id: {s}\n", .{sample.id})) != null);
        try testing.expect(std.mem.indexOf(u8, rendered, try std.fmt.allocPrint(a, "role: {s}\n", .{sample.label})) != null);
    }
}

test "activity grouping retains each source's message order, times, and silent endings" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const grouped = try coalesceActivityReports(arena.allocator(), &.{
        .{ .activity = .{ .from_focus = "practice-2", .messages = &.{.{ .text = "first", .observed_at_unix_ms = 10 }}, .ended_at_unix_ms = null } },
        .{ .input = .{ .from = &.{"operator"}, .text = "Continue.", .observed_at_unix_ms = 11 } },
        .{ .activity = .{ .from_focus = "research-3", .messages = &.{}, .ended_at_unix_ms = 12 } },
        .{ .activity = .{ .from_focus = "practice-2", .messages = &.{.{ .text = "second", .observed_at_unix_ms = 13 }}, .ended_at_unix_ms = null } },
        .{ .activity = .{ .from_focus = "practice-2", .messages = &.{}, .ended_at_unix_ms = 14 } },
    });
    const expected: []const Event = &.{
        .{ .activity = .{ .from_focus = "practice-2", .messages = &.{
            .{ .text = "first", .observed_at_unix_ms = 10 },
            .{ .text = "second", .observed_at_unix_ms = 13 },
        }, .ended_at_unix_ms = 14 } },
        .{ .input = .{ .from = &.{"operator"}, .text = "Continue.", .observed_at_unix_ms = 11 } },
        .{ .activity = .{ .from_focus = "research-3", .messages = &.{}, .ended_at_unix_ms = 12 } },
    };
    try std.testing.expectEqualDeep(expected, grouped);
}
