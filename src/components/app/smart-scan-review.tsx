import { useEffect, useId, useState } from "react";
import { scanDocumentText, type ScanKind } from "@/lib/smart-scan";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";

const MAX_IMAGE_BYTES = 10 * 1024 * 1024;
const IMAGE_TYPES = ["image/jpeg", "image/png", "image/webp"];

export function SmartScanReview({ kind, currency, values, fillBlank, disabled }: {
  kind: ScanKind;
  currency?: string | undefined;
  values: Record<string, string>;
  fillBlank: (values: Record<string, string>) => void;
  disabled: boolean;
}) {
  const id = useId();
  const [image, setImage] = useState<File | null>(null);
  const [preview, setPreview] = useState("");
  const [fileError, setFileError] = useState("");
  const [text, setText] = useState("");
  const [result, setResult] = useState<ReturnType<typeof scanDocumentText> | null>(null);

  useEffect(() => {
    if (!image) { setPreview(""); return; }
    const url = URL.createObjectURL(image);
    setPreview(url);
    return () => URL.revokeObjectURL(url);
  }, [image]);

  function choose(file: File) {
    setFileError("");
    setImage(null);
    if (!IMAGE_TYPES.includes(file.type) || file.size === 0 || file.size > MAX_IMAGE_BYTES) {
      setFileError("Choose a JPEG, PNG or WebP image up to 10 MB.");
      return;
    }
    setImage(file);
  }

  const ready = (result?.suggestions ?? []).filter((field) => !values[field.name]?.trim());
  return (
    <details className="rounded-lg border bg-accent/20 p-3">
      <summary className="cursor-pointer py-1 text-sm font-semibold">Smart Scan · review document</summary>
      <div className="mt-3 space-y-3 text-sm">
        <p className="text-muted-foreground">Preview a photo for manual entry, or paste text copied from the document. Photos and pasted text stay in this form on your device. Only fields you submit are saved.</p>
        <div className="space-y-1">
          <Label htmlFor={`${id}-photo`}>Document photo</Label>
          <Input id={`${id}-photo`} type="file" accept={IMAGE_TYPES.join(",")} disabled={disabled}
            onChange={(event) => {
              const file = event.target.files?.[0];
              if (file) choose(file);
              event.currentTarget.value = "";
            }} />
        </div>
        {fileError && <p role="alert" className="text-destructive">{fileError}</p>}
        {image && preview && (
          <figure className="space-y-2">
            <img src={preview} alt="Selected document for manual review" className="max-h-80 max-w-full rounded border object-contain"
              onError={() => { setImage(null); setFileError("The photo could not be opened."); }} />
            <figcaption className="flex flex-wrap items-center gap-2">
              <span className="[overflow-wrap:anywhere]">{image.name}</span>
              <Button type="button" variant="outline" size="sm" disabled={disabled} onClick={() => setImage(null)}>Remove photo</Button>
            </figcaption>
          </figure>
        )}
        <div className="space-y-1">
          <Label htmlFor={`${id}-text`}>Pasted document text</Label>
          <p id={`${id}-hint`} className="text-xs text-muted-foreground">
            Use one label and value per line. {kind === "delivery"
              ? "Examples: Delivery note number: DN-101; Declared litres: 1,250.5"
              : "Examples: Invoice number: INV-101; Total including tax: 1250.50. Use YYYY-MM-DD for dates."}
          </p>
          <Textarea id={`${id}-text`} aria-describedby={`${id}-hint`} rows={4} maxLength={12_000} value={text} disabled={disabled}
            onChange={(event) => { setText(event.target.value); setResult(null); }} />
        </div>
        <Button type="button" variant="outline" disabled={disabled || !text.trim()} onClick={() => setResult(scanDocumentText(kind, text, currency))}>Find fields</Button>
        {result && (
          <div className="space-y-2">
            {result.unresolved.length > 0 && <p role="status" className="text-muted-foreground">Check the format or enter by hand: {result.unresolved.join(", ")}.</p>}
            {result.suggestions.length === 0 ? <p role="status">No supported fields found.</p> : (
              <>
                <p>Verify these values against the document before filling the form.</p>
                <dl className="grid gap-2 sm:grid-cols-2">
                  {result.suggestions.map((field) => <div className="min-w-0 rounded border p-2" key={field.name}>
                    <dt className="font-medium">{field.label}</dt>
                    <dd className="[overflow-wrap:anywhere]">{field.value}</dd>
                    {values[field.name]?.trim() && <dd className="text-xs text-muted-foreground">Form already filled</dd>}
                  </div>)}
                </dl>
                <Button type="button" disabled={disabled || !ready.length}
                  onClick={() => fillBlank(Object.fromEntries(ready.map((field) => [field.name, field.value])))}>Fill empty fields</Button>
              </>
            )}
          </div>
        )}
      </div>
    </details>
  );
}
