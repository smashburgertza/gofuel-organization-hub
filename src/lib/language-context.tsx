import { createContext, useContext, useEffect, useState, type ReactNode } from "react";
import { translate, type Language, type MessageKey } from "@/lib/language";

const LanguageContext = createContext({
  language: "en" as Language,
  setLanguage: (_language: Language) => {},
  t: (key: MessageKey) => translate("en", key),
});

export function LanguageProvider({ userId, children }: { userId: string; children: ReactNode }) {
  const [language, setValue] = useState<Language>("en");
  const key = "gofuel.language." + userId;
  useEffect(() => {
    try { setValue(window.localStorage.getItem(key) === "sw" ? "sw" : "en"); } catch { setValue("en"); }
  }, [key]);
  function setLanguage(value: Language) {
    setValue(value);
    try { window.localStorage.setItem(key, value); } catch { /* preference is session-only */ }
  }
  return <LanguageContext.Provider value={{ language, setLanguage, t: (message) => translate(language, message) }}>{children}</LanguageContext.Provider>;
}

export function useLanguage() { return useContext(LanguageContext); }
