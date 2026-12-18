import { describe, expect, it } from "vitest";

import { parseStatementCsv, toCsv } from "@/lib/money";

describe("bank statement file", () => {
  it("reads dates, quoted descriptions and signed amounts without changing the figures", () => {
    const r = parseStatementCsv('Date,Description,Reference,Amount\r\n2026-12-01,"Cash deposit, Mikocheni",DEP-1,400000\n02/12/2026,Bank charges,,-2500.50\n');
    expect(r.error).toBeNull();
    expect(r.lines).toEqual([
      { date: "2026-12-01", description: "Cash deposit, Mikocheni", reference: "DEP-1", amount: "400000" },
      { date: "2026-12-02", description: "Bank charges", reference: "", amount: "-2500.50" },
    ]);
  });

  it("removes thousands separators but refuses a zero amount, three decimals, a bad date and missing columns", () => {
    expect(parseStatementCsv("date,description,amount\n2026-12-01,Deposit,\"1,250,000.00\"").lines[0]?.amount).toBe("1250000.00");
    expect(parseStatementCsv("date,description,amount\n2026-12-01,Deposit,0.00").error).toBe("Row 2: the amount must be a number other than zero with at most two decimals");
    expect(parseStatementCsv("date,description,amount\n2026-12-01,Deposit,10.005").error).toBe("Row 2: the amount must be a number other than zero with at most two decimals");
    expect(parseStatementCsv("date,description,amount\n1 Dec 2026,Deposit,10").error).toBe("Row 2: the date must look like 2026-12-31 or 31/12/2026");
    expect(parseStatementCsv("date,details,amount\n2026-12-01,Deposit,10").error).toBe("The first row must name the columns: date, description, reference, amount");
    expect(parseStatementCsv("date,description,amount\n").error).toBe("The file has no statement lines");
  });
});

describe("CSV download", () => {
  it("quotes commas and quotes and keeps amounts as the text the database returned", () => {
    expect(toCsv([["Account", "Amount"], ['Rent, "office"', "1250000.00"], ["Empty", null]])).toBe('Account,Amount\r\n"Rent, ""office""",1250000.00\r\nEmpty,');
  });
});
