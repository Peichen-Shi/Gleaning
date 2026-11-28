export const postSections = {
  notes: { title: "小记", description: "几百字的日常、片段与随想。" },
  essays: { title: "长文", description: "关于阅读与生活，慢一点写完的文章。" },
} as const;

export const postSectionIds = ["notes", "essays"] as const;
