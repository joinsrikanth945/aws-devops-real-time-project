package com.sreekode.taskflow.task;

import java.util.List;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
public class TaskService {

    private final TaskRepository repository;

    public TaskService(TaskRepository repository) {
        this.repository = repository;
    }

    @Transactional(readOnly = true)
    public List<Task> list(Task.Status status) {
        return status == null ? repository.findAllByOrderByIdAsc() : repository.findByStatusOrderByIdAsc(status);
    }

    @Transactional(readOnly = true)
    public Task get(Long id) {
        return repository.findById(id).orElseThrow(() -> new TaskNotFoundException(id));
    }

    @Transactional
    public Task create(TaskRequest request) {
        Task task = new Task(request.title().strip(), request.description());
        if (request.status() != null) {
            task.update(task.getTitle(), task.getDescription(), request.status());
        }
        return repository.save(task);
    }

    @Transactional
    public Task update(Long id, TaskRequest request) {
        Task task = get(id);
        task.update(request.title().strip(), request.description(), request.status());
        return repository.save(task);
    }

    @Transactional
    public void delete(Long id) {
        if (!repository.existsById(id)) {
            throw new TaskNotFoundException(id);
        }
        repository.deleteById(id);
    }
}
