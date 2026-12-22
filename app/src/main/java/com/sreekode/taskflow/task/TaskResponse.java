package com.sreekode.taskflow.task;

import java.time.Instant;

/** What the API returns. Keeps the database entity out of the HTTP contract. */
public record TaskResponse(Long id, String title, String description, Task.Status status,
                           Task.Priority priority, Instant createdAt, Instant updatedAt) {

    static TaskResponse from(Task t) {
        return new TaskResponse(t.getId(), t.getTitle(), t.getDescription(), t.getStatus(),
                t.getPriority(), t.getCreatedAt(), t.getUpdatedAt());
    }
}
