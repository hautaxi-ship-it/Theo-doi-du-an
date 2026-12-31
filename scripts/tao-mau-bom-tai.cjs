// Tạo bản mẫu BOM để tải lên phần mềm: giữ nguyên mọi sheet và công thức của bom-mau/BOM_CHUAN.xlsx,
// chỉ đổi tiêu đề cột GB thành “Chiều dài đường hàn (m/CT)”. Chạy: node scripts/tao-mau-bom-tai.cjs
const fs = require('fs');
const XLSX = require('xlsx');

const zip = XLSX.CFB.read(fs.readFileSync('bom-mau/BOM_CHUAN.xlsx'), { type: 'buffer' });
const muc = zip.FileIndex[zip.FullPaths.findIndex((p) => p.endsWith('xl/sharedStrings.xml'))];
const xml = Buffer.from(muc.content).toString('utf8');
const cu = /(<t[^>]*>)\s*Chiều dài đường hàn\s*(<\/t>)/g;
if ((xml.match(cu) || []).length !== 1) throw new Error('Không thấy đúng một tiêu đề “Chiều dài đường hàn”');
muc.content = Buffer.from(xml.replace(cu, '$1Chiều dài đường hàn (m/CT)$2'), 'utf8');
muc.size = muc.content.length;
fs.writeFileSync('bom-mau/BOM_CHUAN_TAI.xlsx', XLSX.CFB.write(zip, { fileType: 'zip', type: 'buffer', compression: true }));
console.log('đã tạo bom-mau/BOM_CHUAN_TAI.xlsx');
