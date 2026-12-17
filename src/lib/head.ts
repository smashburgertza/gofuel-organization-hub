export function pageHead(title: string, description: string, options: { index?: boolean } = {}) {
  const full = `${title} — GoFuel AI`;
  return {
    meta: [
      { title: full },
      { name: "description", content: description },
      { property: "og:title", content: full },
      { property: "og:description", content: description },
      { property: "og:type", content: "website" },
      { name: "twitter:card", content: "summary" },
      ...(options.index ? [] : [{ name: "robots", content: "noindex" }]),
    ],
  };
}
