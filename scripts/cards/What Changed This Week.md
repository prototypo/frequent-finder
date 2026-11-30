---
data: commits finished
---
Tell me what changed in my projects in the last seven days, from the commits and the finished tasks. Use plain words, for a reader who did not see the code.

One group per project that has commits or finished tasks. The group title is the project's name. The project with the most commits is first. Projects with only finished tasks come after those. At most ten groups.

In each group, first the changes, then the finished tasks:

1. Two to four list items for what changed, from the commits. Each item is one thing: a new feature, a fix, or a piece of work, in one short line. Put commits that belong together in one item. Do not copy a commit message word for word, and do not list every commit. Do not give a number of commits. A project with no commits has no such items.

2. Then one list item for each finished task of that project, the newest first. Each starts with "✓ " and then the task's title as it is in the data, or its first words if it is long. At most six. If there are more, the last item is "✓ and N more finished tasks". A project with no finished tasks has no such items.

If there are no commits and no finished tasks at all, write one group "This week" with the one line "Nothing changed in the last seven days."
