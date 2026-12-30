-- =====================================================================
-- 0052 (Mốc 5B, phần 1): 13 giai đoạn kế hoạch và danh mục "Công đoạn BOM" (cột AY–FX của sheet ĐMVT(CHÍNH)).
-- Mọi tính toán giai đoạn đọc hai bảng này. Chạy lại an toàn: không ghi đè chỉnh sửa trên màn hình.
-- =====================================================================
create table if not exists public.kh_gd (
  id int primary key check (id between 1 and 13),
  ten text not null,
  chuan_bi boolean not null default false,
  phan_he text                                              -- phân hệ sẽ nối tự động (4 giai đoạn chuẩn bị)
);
insert into public.kh_gd (id, ten, chuan_bi, phan_he) values
  (1,'Hồ sơ kỹ thuật SX',true,'Kỹ thuật'), (2,'Kiểm tra vật tư',true,'Kho, Cung ứng'), (3,'Nesting',true,'Nesting'), (4,'Giao việc máy',true,'Điều độ'),
  (5,'Tạo phôi',false,null), (6,'Định hình',false,null), (7,'Gia công cắt gọt',false,null), (8,'Hàn',false,null), (9,'Xử lý bề mặt',false,null),
  (10,'Vật tư mua ngoài',false,null), (11,'Lắp ráp',false,null), (12,'Đóng kiện',false,null), (13,'Giao hàng',false,null)
on conflict (id) do nothing;

create table if not exists public.bom_cd (
  cot text primary key,                                     -- cột Excel của BOM chuẩn
  tt int not null,
  plant text,                                               -- THCK / NMK / TBCD; null = bên ngoài
  xuong text,
  ten text not null,
  gd int references public.kh_gd (id),                      -- null = kho / ngoài phạm vi / sau giao
  loai text not null default 'TRONG' check (loai in ('TRONG', 'GC_NGOAI', 'MUA', 'KHO', 'NGOAI_PV')),
  sau_giao boolean not null default false,                  -- hiện riêng, không tính hạn giao
  h_nm text, h_nhom text, h_ten text,                       -- tiêu đề trong file (hàng 4, 5, 7) để nhận cột khi file xê dịch
  stage text references public.stages (name) on update cascade on delete set null,   -- công đoạn quét tiến độ
  updated_at timestamptz,
  updated_name text
);
alter table public.kh_gd enable row level security;
alter table public.bom_cd enable row level security;
revoke all on public.kh_gd, public.bom_cd from anon, authenticated;

insert into public.bom_cd (cot, tt, plant, xuong, ten, gd, loai, sau_giao, h_nm, h_nhom, h_ten, stage)
select v.cot, v.tt, v.plant, v.xuong, v.ten, v.gd::int, v.loai, v.sau, v.h_nm, v.h_nhom, v.h_ten, s.name
  from (values
('AY',51,'THCK','X.GC TẠO PHÔI THÉP TẤM','Cắt Tấm',5,'TRONG',false,'THCK','X.GC TẠO PHÔI THÉP TẤM','Cắt Tấm',null),
('AZ',52,'THCK','X.GC TẠO PHÔI THÉP TẤM','Laser',5,'TRONG',false,'THCK','X.GC TẠO PHÔI THÉP TẤM','Laser','Cắt Laser THCK'),
('BA',53,'THCK','X.GC TẠO PHÔI THÉP TẤM','Cắt nhiệt',5,'TRONG',false,'THCK','X.GC TẠO PHÔI THÉP TẤM','Cắt nhiệt',null),
('BB',54,'THCK','X.GC TẠO PHÔI THÉP TẤM','PLM tay TP',5,'TRONG',false,'THCK','X.GC TẠO PHÔI THÉP TẤM','PLM tay TP',null),
('BC',55,'THCK','X.GC TẠO PHÔI THÉP TẤM','VM',5,'TRONG',false,'THCK','X.GC TẠO PHÔI THÉP TẤM','VM',null),
('BD',56,'THCK','X.GC TẠO PHÔI THÉP TẤM','Mài',5,'TRONG',false,'THCK','X.GC TẠO PHÔI THÉP TẤM','Mài',null),
('BE',57,'THCK','X.GC TẠO PHÔI THÉP ỐNG/HỘP/HÌNH','Cắt NC ống, hộp',5,'TRONG',false,'THCK','X.GC TẠO PHÔI THÉP ỐNG/HỘP/HÌNH','Cắt NC ống, hộp',null),
('BF',58,'THCK','X.GC TẠO PHÔI THÉP ỐNG/HỘP/HÌNH','Laser ống/ hộp/ hình',5,'TRONG',false,'THCK','X.GC TẠO PHÔI THÉP ỐNG/HỘP/HÌNH','Laser ống/ hộp/ hình',null),
('BG',59,'THCK','X.GC TẠO PHÔI THÉP ỐNG/HỘP/HÌNH','Cưa Vòng',5,'TRONG',false,'THCK','X.GC TẠO PHÔI THÉP ỐNG/HỘP/HÌNH','Cưa Vòng',null),
('BH',60,'THCK','X.GC TẠO PHÔI THÉP ỐNG/HỘP/HÌNH','PLM tay',5,'TRONG',false,'THCK','X.GC TẠO PHÔI THÉP ỐNG/HỘP/HÌNH','PLM tay',null),
('BI',61,'THCK','X.GC TẠO PHÔI THÉP ỐNG/HỘP/HÌNH','Uốn/Lốc',6,'TRONG',false,'THCK','X.GC TẠO PHÔI THÉP ỐNG/HỘP/HÌNH','Uốn/Lốc',null),
('BJ',62,'THCK','X.GC ĐỊNH HÌNH','Đột/ dập',6,'TRONG',false,'THCK','X.GC ĐỊNH HÌNH','Đột/ dập',null),
('BK',63,'THCK','X.GC ĐỊNH HÌNH','Chấn NC/ CNC',6,'TRONG',false,'THCK','X.GC ĐỊNH HÌNH','Chấn NC/ CNC','Chấn THCK'),
('BL',64,'THCK','X.GC ĐỊNH HÌNH','Lắp ráp LKCK ô tô',11,'TRONG',false,'THCK','X.GC ĐỊNH HÌNH','Lắp ráp LKCK ô tô',null),
('BM',65,'THCK','X.GC ĐỊNH HÌNH','Cán kệ kho lạnh',6,'TRONG',false,'THCK','X.GC ĐỊNH HÌNH','Cán kệ kho lạnh',null),
('BN',66,'THCK','X.GC CẮT GỌT','Đúc nhôm',7,'TRONG',false,'THCK','X.GC CẮT GỌT','Đúc nhôm',null),
('BO',67,'THCK','X.GC CẮT GỌT','Cưa Vòng',7,'TRONG',false,'THCK','X.GC CẮT GỌT','Cưa Vòng',null),
('BP',68,'THCK','X.GC CẮT GỌT','Tiện',7,'TRONG',false,'THCK','X.GC CẮT GỌT','Tiện',null),
('BQ',69,'THCK','X.GC CẮT GỌT','Phay',7,'TRONG',false,'THCK','X.GC CẮT GỌT','Phay',null),
('BR',70,'THCK','X.GC CẮT GỌT','Nguội',7,'TRONG',false,'THCK','X.GC CẮT GỌT','Nguội',null),
('BS',71,'THCK','X.GC CẮT GỌT','Nhiệt luyện',7,'TRONG',false,'THCK','X.GC CẮT GỌT','Nhiệt luyện',null),
('BT',72,'THCK','X.HÀN THÙNG XE','Cán Tole-Diềm',6,'TRONG',false,'THCK','X.HÀN THÙNG XE','Cán Tole-Diềm',null),
('BU',73,'THCK','X.HÀN THÙNG XE','PLM tay HT',8,'TRONG',false,'THCK','X.HÀN THÙNG XE','PLM tay HT',null),
('BV',74,'THCK','X.HÀN THÙNG XE','Hàn Thùng tải',8,'TRONG',false,'THCK','X.HÀN THÙNG XE','Hàn Thùng tải',null),
('BW',75,'THCK','X.HÀN THÙNG XE','Hàn Thùng Ben',8,'TRONG',false,'THCK','X.HÀN THÙNG XE','Hàn Thùng Ben',null),
('BX',76,'THCK','X.HÀN THÙNG XE','Lắp ráp Thùng',11,'TRONG',false,'THCK','X.HÀN THÙNG XE','Lắp ráp Thùng',null),
('BY',77,'THCK','X. HÀN SMRM','XH LKR',8,'TRONG',false,'THCK','X. HÀN SMRM','XH LKR',null),
('BZ',78,'THCK','X. HÀN SMRM','XH KX',8,'TRONG',false,'THCK','X. HÀN SMRM','XH KX',null),
('CA',79,'THCK','X. HÀN LINH KIỆN CƠ KHÍ','Lốc',8,'TRONG',false,'THCK','X. HÀN LINH KIỆN CƠ KHÍ','Lốc',null),
('CB',80,'THCK','X. HÀN LINH KIỆN CƠ KHÍ','Hàn LK NĐH ghế',8,'TRONG',false,'THCK','X. HÀN LINH KIỆN CƠ KHÍ','Hàn LK NĐH ghế',null),
('CC',81,'THCK','X. HÀN LINH KIỆN CƠ KHÍ','Hàn LK Tải/ Bus',8,'TRONG',false,'THCK','X. HÀN LINH KIỆN CƠ KHÍ','Hàn LK Tải/ Bus',null),
('CD',82,'THCK','X. HÀN LINH KIỆN CƠ KHÍ','Hàn SP trong nước',8,'TRONG',false,'THCK','X. HÀN LINH KIỆN CƠ KHÍ','Hàn SP trong nước',null),
('CE',83,'THCK','X. HÀN LINH KIỆN CƠ KHÍ','Hàn SP xuất khẩu',8,'TRONG',false,'THCK','X. HÀN LINH KIỆN CƠ KHÍ','Hàn SP xuất khẩu',null),
('CF',84,'THCK','X. HÀN LINH KIỆN CƠ KHÍ','Lắp ráp LKCK',11,'TRONG',false,'THCK','X. HÀN LINH KIỆN CƠ KHÍ','Lắp ráp LKCK',null),
('CG',85,'THCK','X. HÀN LINH KIỆN CƠ KHÍ','Plasma tay',8,'TRONG',false,'THCK','X. HÀN LINH KIỆN CƠ KHÍ','Plasma tay',null),
('CH',86,'THCK','X. SẢN XUẤT MÂM XE','SX ĐĨA',6,'TRONG',false,'THCK','X. SẢN XUẤT MÂM XE','SX ĐĨA',null),
('CI',87,'THCK','X. SẢN XUẤT MÂM XE','SX VÀNH',6,'TRONG',false,'THCK','X. SẢN XUẤT MÂM XE','SX VÀNH',null),
('CJ',88,'THCK','X. SẢN XUẤT MÂM XE','Hàn Mâm xe',8,'TRONG',false,'THCK','X. SẢN XUẤT MÂM XE','Hàn Mâm xe',null),
('CK',89,'THCK','X. XỬ LÝ BỀ MẶT','Phun bi',9,'TRONG',false,'THCK','X. XỬ LÝ BỀ MẶT','Phun bi',null),
('CL',90,'THCK','X. XỬ LÝ BỀ MẶT','Phốt phát',9,'TRONG',false,'THCK','X. XỬ LÝ BỀ MẶT','Phốt phát',null),
('CM',91,'THCK','X. XỬ LÝ BỀ MẶT','ED',9,'TRONG',false,'THCK','X. XỬ LÝ BỀ MẶT','ED',null),
('CN',92,'THCK','X. XỬ LÝ BỀ MẶT','Xi mạ',9,'TRONG',false,'THCK','X. XỬ LÝ BỀ MẶT','Xi mạ',null),
('CO',93,'THCK','X. XỬ LÝ BỀ MẶT','Sơn bột',9,'TRONG',false,'THCK','X. XỬ LÝ BỀ MẶT','Sơn bột',null),
('CP',94,'THCK','X. XỬ LÝ BỀ MẶT','Sơn màu',9,'TRONG',false,'THCK','X. XỬ LÝ BỀ MẶT','Sơn màu',null),
('CQ',95,'THCK','Gác Thùng','Gác Thùng',11,'TRONG',false,'THCK','Gác Thùng','Gác Thùng',null),
('CR',96,'THCK','Kho THCK','Kho THCK',null,'KHO',false,'THCK','Kho THCK','Kho THCK','Kho THCK'),
('CS',97,'NMK','Gia công','Phay cơ',7,'TRONG',false,'NMK','Gia công','Phay cơ',null),
('CT',98,'NMK','Gia công','Tiện cơ',7,'TRONG',false,'NMK','Gia công','Tiện cơ','Tiện NMK'),
('CU',99,'NMK','Gia công','Khoan lỗ sâu CNC',7,'TRONG',false,'NMK','Gia công','Khoan lỗ sâu CNC',null),
('CV',100,'NMK','Gia công','Phay CNC',7,'TRONG',false,'NMK','Gia công','Phay CNC','Phay CNC NMK'),
('CW',101,'NMK','Gia công','Làm nguội',7,'TRONG',false,'NMK','Gia công','Làm nguội',null),
('CX',102,'NMK','Gia công','Nhiệt luyện SKD',7,'TRONG',false,'NMK','Gia công','Nhiệt luyện SKD',null),
('CY',103,'NMK','Gia công','Mài mặt phẳng',7,'TRONG',false,'NMK','Gia công','Mài mặt phẳng','Mài NMK'),
('CZ',104,'NMK','Gia công','Cắt dây',7,'TRONG',false,'NMK','Gia công','Cắt dây',null),
('DA',105,'NMK','Gia công','Bắn điện',7,'TRONG',false,'NMK','Gia công','Bắn điện',null),
('DB',106,'NMK','Gia công','Kiểm tra',11,'TRONG',false,'NMK','Gia công','Kiểm tra',null),
('DC',107,'NMK','Gia công','Lắp ráp',11,'TRONG',false,'NMK','Gia công','Lắp ráp',null),
('DD',108,'NMK','Gia công','Thử Khuôn',11,'TRONG',false,'NMK','Gia công','Thử Khuôn',null),
('DE',109,'NMK','Kho','Kho',null,'KHO',false,'NMK','Kho','Kho','Kho NMK'),
('DF',110,null,'Gia Công','Đột CNC',null,'NGOAI_PV',false,'NHÀ MÁY SẢN XUẤT LINH KIỆN KHUNG THÂN VỎ Ô TÔ THACO','Gia Công','Đột CNC',null),
('DG',111,null,'Gia Công','Dập',null,'NGOAI_PV',false,'NHÀ MÁY SẢN XUẤT LINH KIỆN KHUNG THÂN VỎ Ô TÔ THACO','Gia Công','Dập',null),
('DH',112,null,'Gia Công','Laser 3D',null,'NGOAI_PV',false,'NHÀ MÁY SẢN XUẤT LINH KIỆN KHUNG THÂN VỎ Ô TÔ THACO','Gia Công','Laser 3D',null),
('DI',113,null,'Gia Công · Hàn','Hàn đai ốc',null,'NGOAI_PV',false,'NHÀ MÁY SẢN XUẤT LINH KIỆN KHUNG THÂN VỎ Ô TÔ THACO','Gia Công','Hàn đai ốc',null),
('DJ',114,null,'Gia Công','Hàn Bấm',null,'NGOAI_PV',false,'NHÀ MÁY SẢN XUẤT LINH KIỆN KHUNG THÂN VỎ Ô TÔ THACO','Gia Công','Hàn Bấm',null),
('DK',115,null,'Gia Công','Hàn CO2',null,'NGOAI_PV',false,'NHÀ MÁY SẢN XUẤT LINH KIỆN KHUNG THÂN VỎ Ô TÔ THACO','Gia Công','Hàn CO2',null),
('DL',116,null,'Gia Công','Chuyền tán chassis',null,'NGOAI_PV',false,'NHÀ MÁY SẢN XUẤT LINH KIỆN KHUNG THÂN VỎ Ô TÔ THACO','Gia Công','Chuyền tán chassis',null),
('DM',117,null,'Gấp mí','Gấp mí',null,'NGOAI_PV',false,'NHÀ MÁY SẢN XUẤT LINH KIỆN KHUNG THÂN VỎ Ô TÔ THACO','Gấp mí','Gấp mí',null),
('DN',118,null,'Kho KTV','Kho KTV',null,'NGOAI_PV',false,'NHÀ MÁY SẢN XUẤT LINH KIỆN KHUNG THÂN VỎ Ô TÔ THACO','Kho KTV','Kho KTV',null),
('DO',119,'TBCD','Kho (VT đầu vào)','Kho (VT đầu vào)',null,'KHO',false,'Thiết Bị Chuyên Dụng','Kho (VT đầu vào)','Kho (VT đầu vào)','Kho TBCD'),
('DP',120,'TBCD','Processing billet/ Tạo phôi','Laser thép tấm',5,'TRONG',false,'Thiết Bị Chuyên Dụng','Processing billet/ Tạo phôi','Laser thép tấm',null),
('DQ',121,'TBCD','Processing billet/ Tạo phôi','Laser thép hình',5,'TRONG',false,'Thiết Bị Chuyên Dụng','Processing billet/ Tạo phôi','Laser thép hình',null),
('DR',122,'TBCD','Processing billet/ Tạo phôi','Cắt oxy-gas',5,'TRONG',false,'Thiết Bị Chuyên Dụng','Processing billet/ Tạo phôi','Cắt oxy-gas',null),
('DS',123,'TBCD','Processing billet/ Tạo phôi','Cưa vòng',5,'TRONG',false,'Thiết Bị Chuyên Dụng','Processing billet/ Tạo phôi','Cưa vòng',null),
('DT',124,'TBCD','Processing billet/ Tạo phôi','Plasma tay',5,'TRONG',false,'Thiết Bị Chuyên Dụng','Processing billet/ Tạo phôi','Plasma tay',null),
('DU',125,'TBCD','Processing billet/ Tạo phôi','Vát mép',5,'TRONG',false,'Thiết Bị Chuyên Dụng','Processing billet/ Tạo phôi','Vát mép',null),
('DV',126,'TBCD','Processing billet/ Tạo phôi','Khoan Taro',7,'TRONG',false,'Thiết Bị Chuyên Dụng','Processing billet/ Tạo phôi','Khoan Taro',null),
('DW',127,'TBCD','Processing billet/ Tạo phôi','Chấn',6,'TRONG',false,'Thiết Bị Chuyên Dụng','Processing billet/ Tạo phôi','Chấn',null),
('DX',128,'TBCD','Processing billet/ Tạo phôi','Lốc/ Uốn/Ống gió',6,'TRONG',false,'Thiết Bị Chuyên Dụng','Processing billet/ Tạo phôi','Lốc/ Uốn/Ống gió',null),
('DY',129,'TBCD','Processing billet/ Tạo phôi','Loe ống',6,'TRONG',false,'Thiết Bị Chuyên Dụng','Processing billet/ Tạo phôi','Loe ống',null),
('DZ',130,'TBCD','Weld/ Hàn · CNN & CCCD','CNN',8,'TRONG',false,'Thiết Bị Chuyên Dụng','Weld/ Hàn','CNN',null),
('EA',131,'TBCD','Weld/ Hàn','CCCD',8,'TRONG',false,'Thiết Bị Chuyên Dụng','Weld/ Hàn','CCCD',null),
('EB',132,'TBCD','Weld/ Hàn','KLM',8,'TRONG',false,'Thiết Bị Chuyên Dụng','Weld/ Hàn','KLM',null),
('EC',133,'TBCD','Weld/ Hàn · KCT & TBNC','KCT',8,'TRONG',false,'Thiết Bị Chuyên Dụng','Weld/ Hàn','KCT','Hàn KCT TBCD'),
('ED',134,'TBCD','Weld/ Hàn','TBNC',8,'TRONG',false,'Thiết Bị Chuyên Dụng','Weld/ Hàn','TBNC',null),
('EE',135,'TBCD','Paint/ Sơn','Phun bi',9,'TRONG',false,'Thiết Bị Chuyên Dụng','Paint/ Sơn','Phun bi',null),
('EF',136,'TBCD','Paint/ Sơn','Phun thuỷ tinh',9,'TRONG',false,'Thiết Bị Chuyên Dụng','Paint/ Sơn','Phun thuỷ tinh',null),
('EG',137,'TBCD','Paint/ Sơn','Sơn màu',9,'TRONG',false,'Thiết Bị Chuyên Dụng','Paint/ Sơn','Sơn màu','Sơn TBCD'),
('EH',138,'TBCD','Kho (Xuất vật tư gia công ngoài nhà máy)','Kho (Xuất vật tư gia công ngoài nhà máy)',null,'KHO',false,'Thiết Bị Chuyên Dụng','Kho (Xuất vật tư gia công ngoài nhà máy)','Kho (Xuất vật tư gia công ngoài nhà máy)',null),
('EI',139,'TBCD','Assembly workshop/ X. Lắp Ráp','Tóp ống',11,'TRONG',false,'Thiết Bị Chuyên Dụng','Assembly workshop/ X. Lắp Ráp','Tóp ống',null),
('EJ',140,'TBCD','Assembly workshop/ X. Lắp Ráp','Nối băng tải',11,'TRONG',false,'Thiết Bị Chuyên Dụng','Assembly workshop/ X. Lắp Ráp','Nối băng tải',null),
('EK',141,'TBCD','Assembly workshop/ X. Lắp Ráp','TB CNN',11,'TRONG',false,'Thiết Bị Chuyên Dụng','Assembly workshop/ X. Lắp Ráp','TB CNN',null),
('EL',142,'TBCD','Assembly workshop/ X. Lắp Ráp','CCCD',11,'TRONG',false,'Thiết Bị Chuyên Dụng','Assembly workshop/ X. Lắp Ráp','CCCD','Lắp ráp CCCD TBCD'),
('EM',143,'TBCD','Warehouse/ Kho','Đóng kiện',12,'TRONG',false,'Thiết Bị Chuyên Dụng','Warehouse/ Kho','Đóng kiện','Đóng kiện TBCD'),
('EN',144,'TBCD','Warehouse/ Kho','Giao hàng',13,'TRONG',false,'Thiết Bị Chuyên Dụng','Warehouse/ Kho','Giao hàng','Giao hàng TBCD'),
('EO',145,'TBCD','Lắp đặt','Lắp đặt',null,'TRONG',true,'Thiết Bị Chuyên Dụng','Lắp đặt','Lắp đặt',null),
('EP',146,'THCK','X. TBDD · TỔ SẢN XUẤT LKCK Ô TÔ','Hàn KX Ghế DL',8,'TRONG',false,'Xưởng Sản xuất Thiết bị dân dụng','TỔ SẢN XUẤT LKCK Ô TÔ','Hàn KX Ghế DL',null),
('EQ',147,'THCK','X. TBDD · TỔ SẢN XUẤT LKCK Ô TÔ','Hàn Ống xả',8,'TRONG',false,'Xưởng Sản xuất Thiết bị dân dụng','TỔ SẢN XUẤT LKCK Ô TÔ','Hàn Ống xả',null),
('ER',148,'THCK','X. TBDD · TỔ SẢN XUẤT LKCK Ô TÔ','Hàn LK Tải/Bus, Lốc',8,'TRONG',false,'Xưởng Sản xuất Thiết bị dân dụng','TỔ SẢN XUẤT LKCK Ô TÔ','Hàn LK Tải/Bus, Lốc',null),
('ES',149,'THCK','X. TBDD · Tổ. SẢN XUẤT SP TRONG NƯỚC','Hàn kết cấu kim loại & TBCN',8,'TRONG',false,'Xưởng Sản xuất Thiết bị dân dụng','Tổ. SẢN XUẤT SP TRONG NƯỚC','Hàn kết cấu kim loại & TBCN',null),
('ET',150,'THCK','X. TBDD · Tổ. SẢN XUẤT SP TRONG NƯỚC','Hàn Kim loại màu',8,'TRONG',false,'Xưởng Sản xuất Thiết bị dân dụng','Tổ. SẢN XUẤT SP TRONG NƯỚC','Hàn Kim loại màu',null),
('EU',151,'THCK','X. TBDD · Tổ. SẢN XUẤT SP NƯỚC NGOÀI','Hàn SP xuất khẩu',8,'TRONG',false,'Xưởng Sản xuất Thiết bị dân dụng','Tổ. SẢN XUẤT SP NƯỚC NGOÀI','Hàn SP xuất khẩu',null),
('EV',152,'THCK','X. TBDD · Tổ. SẢN XUẤT SP NƯỚC NGOÀI','Lắp ráp SP nước ngoài',11,'TRONG',false,'Xưởng Sản xuất Thiết bị dân dụng','Tổ. SẢN XUẤT SP NƯỚC NGOÀI','Lắp ráp SP nước ngoài',null),
('EW',153,'THCK','X. TBDD · Xưởng Sơn','Sơn bột',9,'TRONG',false,'Xưởng Sản xuất Thiết bị dân dụng','Xưởng Sơn','Sơn bột',null),
('EX',154,'THCK','X. TBDD · Xưởng Sơn','Sơn màu',9,'TRONG',false,'Xưởng Sản xuất Thiết bị dân dụng','Xưởng Sơn','Sơn màu',null),
('EY',155,'THCK','X. TBDD · Kho TBDD','Kho TBDD',null,'KHO',false,'Xưởng Sản xuất Thiết bị dân dụng','Kho TBDD','Kho TBDD','Kho TBDD'),
('EZ',156,'THCK','XH LKR','XH LKR',8,'TRONG',false,'SMRM','XH LKR','XH LKR',null),
('FA',157,'THCK','XH KX','XH KX',8,'TRONG',false,'SMRM','XH KX','XH KX',null),
('FB',158,'THCK','X-Lắp ráp','X-Lắp ráp',11,'TRONG',false,'SMRM','X-Lắp ráp','X-Lắp ráp',null),
('FC',159,'THCK','Kiểm định','Kiểm định',11,'TRONG',false,'SMRM','Kiểm định','Kiểm định',null),
('FD',160,'THCK','Đóng kiện','Đóng kiện',12,'TRONG',false,'SMRM','Đóng kiện','Đóng kiện',null),
('FE',161,'THCK','Kho','Kho',null,'KHO',false,'SMRM','Kho','Kho',null),
('FF',162,null,'Part list','Part list',null,'NGOAI_PV',false,'Part list','Part list','Part list',null),
('FG',163,null,'NM Composite','NM Composite',10,'MUA',false,'NM KHÁC','NM Composite','NM Composite','Composite NM khác'),
('FH',164,null,'NM Cơ điện','NM Cơ điện',10,'MUA',false,'NM KHÁC','NM Cơ điện','NM Cơ điện',null),
('FI',165,null,'NM Nội thất','NM Nội thất',10,'MUA',false,'NM KHÁC','NM Nội thất','NM Nội thất',null),
('FJ',166,null,'Kho NM khác','Kho NM khác',10,'MUA',false,'NM KHÁC','Kho NM khác','Kho NM khác',null),
('FK',167,null,'Mã kẽm Nhúng nóng','Mạ kẽm nhúng nóng',9,'GC_NGOAI',false,'NCC Ngoài','Mã kẽm Nhúng nóng','Mã kẽm Nhúng nóng','Mạ kẽm nhúng nóng'),
('FL',168,null,'Gia công…','Gia công…',10,'MUA',false,'NCC Ngoài','Gia công…','Gia công…',null),
('FM',169,null,'Gia công','TCT THCK',null,'NGOAI_PV',false,'Nguồn gốc','Gia công','TCT THCK',null),
('FN',170,null,'Gia công','NM Khuôn',null,'NGOAI_PV',false,'Nguồn gốc','Gia công','NM Khuôn',null),
('FO',171,null,'Gia công','Thân Võ',null,'NGOAI_PV',false,'Nguồn gốc','Gia công','Thân Võ',null),
('FP',172,null,'Gia công','TBCD',null,'NGOAI_PV',false,'Nguồn gốc','Gia công','TBCD',null),
('FQ',173,null,'Gia công','TBDD',null,'NGOAI_PV',false,'Nguồn gốc','Gia công','TBDD',null),
('FR',174,null,'Gia công','SMRM',null,'NGOAI_PV',false,'Nguồn gốc','Gia công','SMRM',null),
('FS',175,null,'Gia công','Thuộc Chi Tiết Kho Dùng Chung',null,'NGOAI_PV',false,'Nguồn gốc','Gia công','Thuộc Chi Tiết Kho Dùng Chung',null),
('FT',176,null,'Khách hàng cấp','Khách hàng cấp',10,'MUA',false,'Nguồn gốc','Khách hàng cấp','Khách hàng cấp',null),
('FU',177,'THCK','Mua ngoài','THCK',10,'MUA',false,'Nguồn gốc','Mua ngoài','THCK',null),
('FV',178,'TBCD','Mua ngoài','TBCD',10,'MUA',false,'Nguồn gốc','Mua ngoài','TBCD',null),
('FW',179,null,'Phôi thô','THCK',null,'NGOAI_PV',false,'Nguồn gốc','Phôi thô','THCK',null),
('FX',180,null,'Phôi thô','TBCD',null,'NGOAI_PV',false,'Nguồn gốc','Phôi thô','TBCD',null)
  ) v(cot, tt, plant, xuong, ten, gd, loai, sau, h_nm, h_nhom, h_ten, stage)
  left join public.stages s on s.name = v.stage
on conflict (cot) do nothing;

-- quyền
do $$ declare d text := pg_get_functiondef('public.perm_codes()'::regprocedure);
  cu text := '(''danhmuc.thoi_gian_chuan'', ''Thời gian chuẩn & năng lực · Sửa'')';
begin
  if position('danhmuc.cong_doan_bom' in d) = 0 then
    if position(cu in d) = 0 then raise exception 'perm_codes không còn dòng mong đợi'; end if;
    execute replace(d, cu, cu || ', (''danhmuc.cong_doan_bom'', ''Công đoạn BOM · Sửa'')');
  end if;
end $$;
do $$ declare k text; cu text[]; begin
  if exists (select 1 from public.app_migrations where version = '0052') then return; end if;
  update public.role_rights set r = array(select c.code from public.perm_codes() c order by c.o) where cv = 'qt';
  foreach k in array array['kh', 'kt'] loop
    select g.r into cu from public.role_rights g where g.cv = k;
    if cu is not null then perform public.perm_role_put(k, cu || array['danhmuc.cong_doan_bom']); end if;
  end loop;
end $$;

create or replace function public.bom_cd_list() returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.lsx_need('danhmuc.x');
  return jsonb_build_object('can_edit', public.can_do('danhmuc.cong_doan_bom'),
    'gd', (select jsonb_agg(to_jsonb(g) order by g.id) from public.kh_gd g),
    'stages', coalesce((select jsonb_agg(s.name order by s.seq, s.name) from public.stages s), '[]'::jsonb),
    'ds', (select jsonb_agg(to_jsonb(c) - 'h_nm' - 'h_nhom' - 'h_ten' order by c.tt) from public.bom_cd c));
end $$;

create or replace function public.bom_cd_put(p_cot text, p jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare c public.bom_cd; ten_ text; gd_ int; loai_ text; st text; pl text;
begin
  perform public.lsx_need('danhmuc.cong_doan_bom');
  select * into c from public.bom_cd where cot = p_cot for update;
  if not found then raise exception 'Không có cột % trong danh mục công đoạn BOM', p_cot; end if;
  ten_ := public.v8_trim(p ->> 'ten');
  if ten_ = '' then raise exception 'Nhập tên công đoạn'; end if;
  loai_ := p ->> 'loai';
  if loai_ is null or loai_ not in ('TRONG', 'GC_NGOAI', 'MUA', 'KHO', 'NGOAI_PV') then raise exception 'Chọn loại công đoạn'; end if;
  gd_ := nullif(p ->> 'gd', '')::int;
  if gd_ is not null and not exists (select 1 from public.kh_gd where id = gd_ and not chuan_bi) then raise exception 'Giai đoạn phải là giai đoạn sản xuất (5–13)'; end if;
  if loai_ in ('KHO', 'NGOAI_PV') then gd_ := null;
  elsif gd_ is null and not coalesce((p ->> 'sau_giao')::boolean, false) then raise exception 'Chọn giai đoạn, hoặc đánh dấu "Sau giao"'; end if;
  pl := nullif(p ->> 'plant', '');
  if pl is not null and pl not in ('THCK', 'NMK', 'TBCD') then raise exception 'Nhà máy không hợp lệ'; end if;
  st := nullif(p ->> 'stage', '');
  if st is not null and not exists (select 1 from public.stages where name = st) then raise exception 'Không có công đoạn quét “%”', st; end if;
  update public.bom_cd set ten = ten_, plant = pl, xuong = nullif(public.v8_trim(p ->> 'xuong'), ''), gd = gd_, loai = loai_,
         sau_giao = coalesce((p ->> 'sau_giao')::boolean, false) and gd_ is null, stage = st, updated_at = now(), updated_name = public.cfg_me()
   where cot = p_cot;
  perform public.cfg_log_add('cat', 'Công đoạn BOM ' || p_cot, jsonb_build_object('chg', jsonb_build_array(jsonb_build_object('t', ten_, 'b', p))));
end $$;

revoke all on function public.bom_cd_list(), public.bom_cd_put(text, jsonb) from public, anon;
grant execute on function public.bom_cd_list(), public.bom_cd_put(text, jsonb) to authenticated;

insert into public.app_migrations (version, name) values ('0052', 'cong_doan_bom') on conflict (version) do nothing;
notify pgrst, 'reload schema';
