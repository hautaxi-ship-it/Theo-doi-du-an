// Tạo bom-mau/BOM_THU_MOC3.xlsx từ bom-mau/BOM_CHUAN.xlsx (giữ tiêu đề, điền 10 dòng thử) để thử màn hình Nhập BOM.
// Cách dùng: node scripts/tao-bom-thu.mjs
import { createRequire } from 'node:module';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { taoBomThu } from './lib/bom-thu.mjs';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const XLSX = createRequire(import.meta.url)('xlsx');
const wb = taoBomThu(XLSX, join(ROOT, 'bom-mau/BOM_CHUAN.xlsx'));
const out = join(ROOT, 'bom-mau/BOM_THU_MOC3.xlsx');
XLSX.writeFile(wb, out, { compression: true });
console.log('Đã tạo', out);
