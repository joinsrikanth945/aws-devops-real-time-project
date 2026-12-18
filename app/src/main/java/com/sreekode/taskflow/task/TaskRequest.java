package com.sreekode.taskflow.task;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

/** What a client sends to create or update a task. Status is optional (new tasks start as TODO). */
public record TaskRequest(
        @NotBlank @Size(max = 120) String title,
        @Size(max = 1000) String description,
        Task.Status status) {
}
