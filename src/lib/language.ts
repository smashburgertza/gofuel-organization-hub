export type Language = "en" | "sw";

export const messages = {
  home: ["Home", "Mwanzo"], tasks: ["Tasks", "Kazi"], search: ["Search", "Tafuta"], more: ["More", "Zaidi"],
  language: ["Language", "Lugha"], openShift: ["Open shift", "Fungua zamu"], closeShift: ["Close shift", "Funga zamu"],
  continueShift: ["Continue", "Endelea"], open: ["Open", "Fungua"], back: ["Back", "Rudi"], next: ["Next", "Endelea"],
  cancel: ["Cancel", "Ghairi"], opening: ["Opening…", "Inafungua…"], shift: ["Shift", "Zamu"], people: ["People", "Wafanyakazi"],
  pumps: ["Pump readings", "Usomaji wa pampu"], tanks: ["Tank readings", "Usomaji wa matangi"], float: ["Cash float", "Fedha za kuanzia zamu"],
  review: ["Review", "Hakiki"], step: ["Step", "Hatua"], of: ["of", "kati ya"], station: ["Station", "Kituo"],
  date: ["Business date", "Tarehe ya shughuli"], late: ["Late", "Imechelewa"], reconcile: ["Reconcile again", "Linganisha tena"],
  litres: ["Saleable litres", "Lita za mauzo"], sales: ["Expected sales", "Mauzo yanayotarajiwa"],
  notSaved: ["Draft on this device, not yet submitted", "Rasimu kwenye kifaa hiki, bado haijawasilishwa"],
  closingIntro: ["Choose a shift to enter readings, cash and explanations, then review and submit.", "Chagua zamu, weka usomaji, fedha na maelezo, kisha hakiki na wasilisha."],
  closingNotice: ["Save each section before submitting. Only saved records are included in the report.", "Hifadhi kila sehemu kabla ya kuwasilisha. Taarifa zilizohifadhiwa pekee ndizo huingia kwenye ripoti."],
  noShifts: ["No open shifts at the stations you can see.", "Hakuna zamu zilizo wazi kwenye vituo unavyoweza kuona."],
  saveMeters: ["Save meter readings", "Hifadhi usomaji wa pampu"], saveTanks: ["Save tank readings", "Hifadhi usomaji wa matangi"],
  saveCash: ["Save cash count and explanation", "Hifadhi hesabu ya fedha na maelezo"], saving: ["Saving…", "Inahifadhi…"],
  submit: ["Submit report", "Wasilisha ripoti"], submitting: ["Submitting…", "Inawasilisha…"],
  unsaved: ["Save your changes before reviewing or submitting.", "Hifadhi mabadiliko kabla ya kuhakiki au kuwasilisha."],
  metersStep: ["1. Closing meter readings", "1. Usomaji wa mwisho wa pampu"],
  tanksStep: ["2. Physical tank readings", "2. Usomaji halisi wa matangi"],
  cashStep: ["3. Cash count, fiscal total and explanation", "3. Hesabu ya fedha, mauzo ya risiti na maelezo"],
  reviewStep: ["4. Review and submit", "4. Hakiki na wasilisha"],
} as const;

export type MessageKey = keyof typeof messages;
export function translate(language: Language, key: MessageKey): string {
  return messages[key][language === "sw" ? 1 : 0];
}
