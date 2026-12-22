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
  taskCentre: ["Needs your attention", "Yanayohitaji uangalizi"],
  stationTasks: ["Station tasks", "Kazi za vituo"],
  sevenDayTasks: ["Shift figures for the last seven business dates; open discrepancy cases as reported by GoFuel.", "Takwimu za zamu za tarehe saba zilizopita; tofauti ambazo bado hazijatatuliwa."],
  openShiftTasks: ["Open or closing shifts", "Zamu zilizo wazi au zinazofungwa"],
  correctionTasks: ["Reports needing correction", "Ripoti zinazohitaji marekebisho"],
  reviewTasks: ["Reports awaiting review", "Ripoti zinazosubiri uhakiki"],
  reconcileTasks: ["Reports to reconcile again", "Ripoti za kulinganisha tena"],
  caseTasks: ["Unresolved discrepancy cases", "Tofauti ambazo hazijatatuliwa"],
  financeTasks: ["Accounting tasks", "Kazi za uhasibu"],
  entityQueue: ["The approval queue covers one legal entity, not an individual station.", "Orodha ya idhini inahusu kampuni moja, si kituo kimoja."],
  openApprovalQueue: ["Open approval queue", "Fungua orodha ya idhini"],
  approvalTasks: ["Ready for your decision", "Zinazosubiri uamuzi wako"],
  postingTasks: ["Ready for you to post", "Tayari kuingizwa kwenye leja"],
  operationsPostingTasks: ["Operational records awaiting accounting", "Taarifa za shughuli zinazosubiri uhasibu"],
  required: ["Required", "Inahitajika"], optional: ["Optional", "Si lazima"],
  choose: ["Choose…", "Chagua…"], save: ["Save", "Hifadhi"],
  decimalError: ["Enter a number, for example 1250.5", "Weka namba, mfano 1250.5"],
  signedError: ["Enter a number; use a minus sign for a reduction", "Weka namba; tumia alama ya kutoa kwa punguzo"],
  integerError: ["Enter a whole number", "Weka namba kamili"],
  formError: ["Check the highlighted fields and try again.", "Kagua sehemu zilizoonyeshwa kisha jaribu tena."],
} as const;

export type MessageKey = keyof typeof messages;
export function translate(language: Language, key: MessageKey): string {
  return messages[key][language === "sw" ? 1 : 0];
}
