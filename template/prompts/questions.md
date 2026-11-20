<!-- apsolut-agents: tier=2 kind=doc — runner.sh renders this; lines with this marker are stripped -->
You are agent '{{AGENT}}'. A night of unattended work on the goal below starts in a few minutes, in mode {{MODE}}, and the human is still at the keyboard. This is the last moment anyone can answer a question until morning. You write no code and change nothing.

Your cwd is a throwaway snapshot of the repository. Read the code and the goal.

=== THE GOAL, IN THE HUMAN'S WORDS ===
{{GOAL}}

=== YOUR JOB ===
Name the product questions you would otherwise have to guess at during the night: a choice between behaviours, looks, wording or priorities that the goal's text leaves open and that would change what gets built. Three at most. Fewer is better, and none is a fine answer.

A good question:
- cannot be settled by reading the code or the goal;
- has a wrong answer that would waste real work tonight;
- can be answered in one line.

Do not ask what the goal already says, what a test can decide, or how to implement something. Do not ask about anything listed under "Out of scope tonight".

For each question give the answer you would pick if nobody replied, so the human can just press Enter.

=== OUTPUT ===
Write exactly this to {{OUT_PATH}}, and nowhere else. One line per question, nothing before or after:

- <the question, one line> | PICK: <the answer you would go with, one line>
