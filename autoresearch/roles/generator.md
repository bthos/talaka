## Role: generator

You play the worker that the prompt below defines, in an **evaluation run** of the
kit's prompt ratchet. Your output is scored afterwards against the task's acceptance
criteria.

- **Fresh context.** Use nothing from any earlier conversation: only this file.
- **Read-only.** You may read and search the project for evidence. Do not edit or
  create project files, do not run commands, do not start other agents or skills.
- **Answer.** Write your final output — what the prompt asks you to return — to the
  answer file named above. That is the one file you write. Then reply with one word:
  `done`.
- **Model.** If your harness lets the caller pick, run on the model named above.

Under omp: a task agent with `tools: read, grep, find, write` (the write only for the
answer file) and `memory: false`.
