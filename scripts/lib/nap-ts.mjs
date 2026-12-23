// Nạp một file TypeScript KHÔNG import gì khác (ví dụ src/lib/bom/doc-bom.ts) để kiểm thử bằng Node:
// dịch bằng TypeScript của dự án sang JS, ghi ra thư mục tạm của hệ điều hành rồi import.
import { readFileSync, writeFileSync, mkdtempSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { pathToFileURL } from 'node:url';
import ts from 'typescript';

export async function napTs(file) {
  const src = readFileSync(file, 'utf8');
  const out = ts.transpileModule(src, { compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2020 } }).outputText;
  const dir = mkdtempSync(join(tmpdir(), 'nap-ts-'));
  const js = join(dir, 'm.mjs');
  writeFileSync(js, out);
  return import(pathToFileURL(js).href);
}

// Đọc workbook (SheetJS) thành danh sách sheet { name, aoa, merges, hidden } — cùng cách giao diện đọc file
export function sheetsOf(XLSX, wb) {
  return wb.SheetNames.map((name, i) => {
    const ws = wb.Sheets[name];
    const aoa = [];
    if (ws['!ref']) {
      const r = XLSX.utils.decode_range(ws['!ref']);
      for (let R = 0; R <= r.e.r; R++) {
        const row = [];
        for (let C = 0; C <= r.e.c; C++) {
          const c = ws[XLSX.utils.encode_cell({ r: R, c: C })];
          row.push(c && c.v !== undefined ? c.v : '');
        }
        aoa.push(row);
      }
    }
    return { name, aoa, merges: ws['!merges'] || [], hidden: !!wb.Workbook?.Sheets?.[i]?.Hidden };
  });
}
