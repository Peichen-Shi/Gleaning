import { defineAstroPaperConfig } from "./src/types/config";

export default defineAstroPaperConfig({
  site: {
    url: "https://gleaning-cda.pages.dev/",
    title: "拾穗",
    description: "拾穗的个人博客，收录麦芒与麦秆。",
    author: "Peichen Shi",
    profile: "https://github.com/Peichen-Shi",
    ogImage: "default-og.jpg",
    lang: "zh-CN",
    timezone: "Asia/Shanghai",
    dir: "ltr",
  },
  posts: {
    perPage: 4,
    perIndex: 4,
    scheduledPostMargin: 15 * 60 * 1000,
  },
  features: {
    lightAndDarkMode: true,
    dynamicOgImage: true,
    showArchives: true,
    showBackButton: true,
    editPost: { enabled: false },
    search: "pagefind",
  },
  socials: [
    { name: "github", url: "https://github.com/Peichen-Shi", linkTitle: "拾穗的 GitHub 主页" },
  ],
});
