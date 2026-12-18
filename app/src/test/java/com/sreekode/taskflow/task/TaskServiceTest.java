package com.sreekode.taskflow.task;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

/** Fast unit tests: no Spring context, the repository is a Mockito mock. */
class TaskServiceTest {

    private TaskRepository repository;
    private TaskService service;

    @BeforeEach
    void setUp() {
        repository = mock(TaskRepository.class);
        when(repository.save(any(Task.class))).thenAnswer(inv -> inv.getArgument(0));
        service = new TaskService(repository);
    }

    @Test
    void createTrimsTheTitleAndStartsAsTodo() {
        Task task = service.create(new TaskRequest("  Write the pipeline  ", "chapter 7", null));

        assertThat(task.getTitle()).isEqualTo("Write the pipeline");
        assertThat(task.getStatus()).isEqualTo(Task.Status.TODO);
    }

    @Test
    void createKeepsAGivenStatus() {
        Task task = service.create(new TaskRequest("Deploy", null, Task.Status.IN_PROGRESS));

        assertThat(task.getStatus()).isEqualTo(Task.Status.IN_PROGRESS);
    }

    @Test
    void getUnknownTaskThrowsNotFound() {
        when(repository.findById(42L)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> service.get(42L))
                .isInstanceOf(TaskNotFoundException.class)
                .hasMessageContaining("42");
    }

    @Test
    void updateChangesFieldsAndKeepsStatusWhenNoneGiven() {
        Task existing = new Task("Old", "old text");
        when(repository.findById(1L)).thenReturn(Optional.of(existing));

        Task updated = service.update(1L, new TaskRequest("New", "new text", null));

        assertThat(updated.getTitle()).isEqualTo("New");
        assertThat(updated.getDescription()).isEqualTo("new text");
        assertThat(updated.getStatus()).isEqualTo(Task.Status.TODO);
    }

    @Test
    void deleteUnknownTaskThrowsAndDeletesNothing() {
        when(repository.existsById(7L)).thenReturn(false);

        assertThatThrownBy(() -> service.delete(7L)).isInstanceOf(TaskNotFoundException.class);
        verify(repository, never()).deleteById(any());
    }
}
