/**
 * Estimate SMS segments using the default GSM 03.38 alphabet and UTF-16 units.
 * Actual device, carrier, provider and national-language-shift behaviour may
 * differ. Extension-table characters cost two septets. Multipart boundaries
 * do not split an escape pair or a UTF-16 surrogate pair.
 */
const GSM_BASIC = new Set(
  Array.from('@£$¥èéùìòÇ\nØø\rÅåΔ_ΦΓΛΩΠΨΣΘΞÆæßÉ !"#¤%&\'()*+,-./0123456789:;<=>?¡ABCDEFGHIJKLMNOPQRSTUVWXYZÄÖÑÜ§¿abcdefghijklmnopqrstuvwxyzäöñüà'),
);
const GSM_EXTENSION = new Set(Array.from('\f^{}\\[~]|€'));

export interface SmsSegmentEstimate {
  segments: number;
  encoding: 'GSM-7' | 'UCS-2';
  units: number;
}

export function smsSegments(body: string): SmsSegmentEstimate {
  const chars = Array.from(body);
  const gsm = chars.every((char) => GSM_BASIC.has(char) || GSM_EXTENSION.has(char));
  const widths = chars.map((char) => gsm ? (GSM_EXTENSION.has(char) ? 2 : 1) : char.length);
  const units = widths.reduce((total, width) => total + width, 0);
  const encoding = gsm ? 'GSM-7' : 'UCS-2';
  if (!units) return { segments: 0, encoding, units };
  const singleCapacity = gsm ? 160 : 70;
  if (units <= singleCapacity) return { segments: 1, encoding, units };
  const multipartCapacity = gsm ? 153 : 67;
  let segments = 1;
  let partUnits = 0;
  for (const width of widths) {
    if (partUnits + width > multipartCapacity) {
      segments++;
      partUnits = 0;
    }
    partUnits += width;
  }
  return { segments, encoding, units };
}
