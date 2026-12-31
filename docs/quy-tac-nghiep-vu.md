# Quy tắc nghiệp vụ — Phần mềm kế hoạch & tiến độ sản xuất khối 3 nhà máy

> Đây là nguồn quy tắc duy nhất. **Đọc file này trước khi làm bất cứ phần nghiệp vụ nào.**
> Khi quy tắc thay đổi, sửa ở đây trước rồi mới sửa code. Ghi ngày cho mỗi lần đổi.
> Cập nhật: 23/12/2026.
> Cấu trúc phân hệ, thứ tự xây và kế hoạch các mốc: `docs/cau-truc-phan-mem.md`, `docs/doi-chieu-chuc-nang.md` (chốt 23/12/2026).

## 1. Phạm vi

- **Thay thế hệ thống cũ:** phần mềm này thay thế hoàn toàn hệ thống "Tiến độ SX" (thư mục `BaoCaoTienDoSanXuat`) cho cả khối 3 nhà máy **THCK, NMK, TBCD**.
- **Dữ liệu cũ:** sau này phải chuyển dữ liệu cũ sang, và nhãn QR cũ vẫn quét được.
- **Nhà máy:**
  - Theo dõi chi tiết **3 nhà máy**: THCK (gồm cả Xưởng Dân dụng), NMK, TBCD.
  - **4 bước bên ngoài**: KTV, SMRM, NMKHAC, NCC.
  - Danh mục cũ có 8 tên nhà máy; sau khi đối chiếu chỉ còn **7 nhà máy**:

  | Tên trong Danh mục sản xuất cũ | Mã | Giai đoạn này |
  |---|---|---|
  | THCK | THCK | Nội bộ, theo dõi chi tiết |
  | TỔNG CÔNG TY THIẾT BỊ CƠ KHÍ DÂN DỤNG | **THCK** (Xưởng Dân dụng, mã xưởng `DD`) | Nội bộ, theo dõi chi tiết |
  | NMK | NMK | Nội bộ, theo dõi chi tiết |
  | Thiết Bị Chuyên Dụng | TBCD | Nội bộ, theo dõi chi tiết |
  | NHÀ MÁY SẢN XUẤT LINH KIỆN KHUNG THÂN VỎ Ô TÔ THACO | KTV | Bước bên ngoài |
  | SMRM | SMRM | Bước bên ngoài |
  | NM KHÁC | NMKHAC | Bước bên ngoài |
  | NCC Ngoài | NCC | Bước bên ngoài |

- **Xưởng Dân dụng** (`DD`) thuộc THCK, đặt ở một khu riêng tách khỏi khuôn viên nhà máy THCK. Trước đây đơn vị này là công ty riêng "TỔNG CÔNG TY THIẾT BỊ CƠ KHÍ DÂN DỤNG".
  - **Công đoạn:** các công đoạn của khối này đều gắn với nhà máy THCK, thuộc nhóm công đoạn / xưởng "Xưởng Dân dụng". Đó là các cột EP–EY trong BOM chuẩn, kể cả "Kho TBDD".
  - **Tiến độ:** theo dõi chi tiết như các xưởng khác của THCK. **Không** phải bước bên ngoài.
  - **Chuyển hàng giữa THCK và Xưởng Dân dụng:** đây là nội bộ cùng nhà máy, nên **không lập IO, không xuất hóa đơn**.
    - Vì hai bên ở khác khu, giao nhận vẫn được ghi lại: bên giao, bên nhận, số lượng, thời gian.
    - Việc ghi này dùng chức năng **chuyển giao giữa công đoạn** của hệ thống cũ.
  - **Cột Nguồn gốc của BOM:** mục "TCT THCK" được hiểu là **THCK**.
- **IO chỉ sinh khi chuyển giữa hai nhà máy có mã khác nhau** (THCK, NMK, TBCD hoặc bước bên ngoài). Chuyển giữa các xưởng trong cùng một nhà máy thì không sinh IO.
- Các mã KTV, NMKHAC, NCC là mã đề xuất đã được duyệt; ADMIN sửa được.
- **Người dùng:**
  - Mỗi người gắn với **1 nhà máy**: THCK / NMK / TBCD, hoặc **KHOI**. KHOI dành cho Ban Kế hoạch Khối và lãnh đạo khối, được xem cả 3 nhà máy.
  - **Chức danh duyệt IO** là thuộc tính riêng, tách khỏi 6 chức vụ phân quyền. Gồm: Chuyên viên kế hoạch, TBP kế hoạch, TP kế hoạch, Kế toán nhà máy, Lãnh đạo.
- **Kế toán:** chưa liên kết phần mềm kế toán.

## 1a. Tài khoản người dùng

- **Ai tạo tài khoản:** chỉ quản trị viên tạo tài khoản và phân quyền cho mọi người dùng. **Không ai tự đăng ký được** (Supabase Auth đã tắt tự đăng ký).
- **Tên đăng nhập là MSNV** (mã số nhân viên), **chỉ gồm chữ số**, ví dụ `205316`. Phần mềm từ chối MSNV có chữ cái, khoảng trắng hay ký hiệu.
- **Cách lưu bên trong:** email `<MSNV>@nhanvien.vn`, giữ đúng đuôi của hệ thống cũ để tương thích bộ SQL cũ và để chuyển tài khoản cũ sau này.
  - Người dùng **không bao giờ phải nhập hay nhìn thấy** "@nhanvien.vn".
  - Mọi màn hình (đăng nhập, Nhân sự, danh sách người dùng, người ký duyệt, nhật ký) chỉ hiển thị và nhận **MSNV kèm họ tên**. Phần mềm tự ghép và tự cắt đuôi email.
- **Mật khẩu ban đầu** = MSNV + `123` (ví dụ `205316123`). Phần mềm tự đặt mật khẩu này khi tạo tài khoản.
- **Bắt buộc đổi mật khẩu ở lần đăng nhập đầu tiên.**
  - Chưa đổi thì chỉ thấy màn hình đổi mật khẩu.
  - Máy chủ cũng chặn: chưa đổi thì không đọc hay ghi được dữ liệu.
  - Mật khẩu mới không được trùng mật khẩu mặc định.
- **Đặt lại mật khẩu:** quản trị viên bấm "Đặt lại mật khẩu" thì mật khẩu trở về MSNV + `123`, và người dùng lại phải đổi ở lần đăng nhập kế tiếp.
- **Khóa / mở khóa:** quản trị viên khóa hoặc mở khóa tài khoản. Tài khoản bị khóa không đăng nhập được.
- **Tài khoản quản trị đầu tiên:**
  - Do quản trị viên tự tạo trên trang Supabase, bằng MSNV của mình và mật khẩu tự đặt (bước 6 của `docs/huong-dan-supabase.md`).
  - Tài khoản này **không bị buộc đổi mật khẩu**.
- **Thông tin của mỗi tài khoản:**
  - MSNV, họ tên.
  - Nhà máy: THCK / NMK / TBCD / Khối.
  - Chức vụ phân quyền: 6 chức vụ của hệ thống cũ, cùng Quản trị.
  - Chức danh duyệt IO: Chuyên viên kế hoạch / TBP kế hoạch / TP kế hoạch / Kế toán nhà máy / Lãnh đạo / không có.
  - Trạng thái khóa.
- **Cơ sở dữ liệu:**
  - Dùng Supabase (PostgreSQL). Giai đoạn thử dùng gói Free (project `ke-hoach-sx-dev`); khi chạy thật thì tự cài trên máy chủ công ty. Không dùng gói trả phí.
  - Không dùng Firebase nữa.

## 2. Mã LSX chung

- **Định dạng:** `[NHÀ_MÁY_ĐẦU_MỐI]-[DÒNG_SP]-[YYYYMM]-[STT]-[LOẠI]`, ví dụ `TBCD-SMRM-202612-0005-L`.
- **Loại lệnh:** `L` hàng loạt, `M` mẫu, `F` lỗi.
- **Lệnh F** dùng tiền tố là nhà máy đầu mối của LSX gốc. Nhà máy sửa lỗi ghi trong nội dung lệnh, không đưa vào mã.
- **Phạm vi:** một LSX chung chạy xuyên qua các nhà máy.
- **Thay cú pháp cũ:** mã này thay hẳn cú pháp cũ `HẠNG_MỤC.STT/Tháng` (ví dụ THUNG.12/12).
- **Mã LSX cũ:** mỗi chi tiết có trường "mã LSX cũ" (`items.lsx_old`), để nhãn QR cũ quét ra đúng LSX sau khi chuyển dữ liệu.

### 2.1. Số thứ tự (STT)

- **Cách đánh số:**
  - Số do máy chủ tự sinh.
  - Dùng **một dãy số nối tiếp CHUNG cho cả khối** trong mỗi tháng, không tách theo nhà máy, dòng sản phẩm hay loại L/M/F.
  - Mỗi tháng đánh lại từ `0001`, theo phần YYYYMM trong mã.
  - Ví dụ tháng 12/2026: `TBCD-SMRM-202612-0001-M`, `THCK-CKXD-202612-0002-L`, `TBCD-SMRM-202612-0003-L`.
- **Tháng (YYYYMM)** lấy theo ngày tạo LSX, tính theo giờ Việt Nam (Asia/Ho_Chi_Minh).
- **Chống trùng khi nhiều người tạo cùng lúc:**
  - Số cấp ở máy chủ, trong hàm SQL lúc lưu: có bảng đếm theo tháng, khóa dòng trong cùng giao dịch. Trình duyệt không bao giờ tự cấp số; form chỉ hiện "số dự kiến".
  - Mã LSX có ràng buộc UNIQUE.
  - Lưu bị lỗi thì giao dịch hoàn tác, nên số không bị mất.
  - LSX đã tạo rồi bị hủy hoặc xóa thì **vẫn giữ số**, không cấp lại.
  - Phải có kiểm thử: nhiều lệnh tạo đồng thời không sinh trùng số.
- **Liên kết M / L / F** của cùng một đơn hàng đi qua nguồn phát sinh (PO / phiếu yêu cầu) và LSX gốc, **không** qua số thứ tự.
- **Điều kiện tạo LSX** (đã duyệt 23/12/2026):
  - Đầu mối phải là nhà máy nội bộ (THCK / NMK / TBCD).
  - Dòng sản phẩm phải thuộc 12 dòng.
  - Người tạo phải có quyền nhập lệnh.
  - Phải có đúng 1 nguồn phát sinh, đủ trường bắt buộc của nguồn đó (mục 2.1a).
- **Chi tiết** chỉ nhập được vào LSX đã tạo trong phần mềm. **LSX đã hủy** không nhận thêm chi tiết. (Duyệt 23/12/2026.)
- Mã cũ dạng `HẠNG_MỤC.STT/Tháng` vẫn đọc được trong lịch sử, nhưng không dùng để nhập chi tiết mới.
- **Cách làm trong phần mềm (0025, 0027):**
  - Hàm cấp số dùng chung là `lsx_issue` (nội bộ, không gọi thẳng). Bảng đếm là `lsx_seq`, bảng đầu LSX là `lsx_plan`.
  - Cấp số ngay: `lsx_create` (nguồn PO, nguồn Phiếu, lệnh F). Cấp số lúc duyệt: `lsx_proposal_approve` (nguồn chỉ đạo BLĐ).
  - Số dự kiến hiện qua `lsx_next_preview`, hàm này không cấp số.

### 2.1a. Nguồn phát sinh LSX (chốt 23/12/2026)

Mỗi LSX phải có **đúng 1 trong 3 nguồn**:

| Nguồn | Trường bắt buộc | Cấp số STT |
|---|---|---|
| **1. PO từ khách hàng** (kể cả PO mẫu) | Số PO | Ngay khi tạo |
| **2. Phiếu yêu cầu đã được BLĐ duyệt** | Số phiếu, người duyệt bên BLĐ, ngày duyệt (không sau hôm nay). Đính kèm phiếu nếu có | Ngay khi tạo |
| **3. Chỉ đạo của BLĐ** | "Mục đích / phục vụ hạng mục" (không để trống). Ghi chú tự động "Theo yêu cầu BLĐ" | Khi TP KH duyệt đề xuất |

- **Nguồn 3 đi qua "Đề xuất LSX":**
  - CV KH lập Đề xuất LSX (đầu mối, dòng SP, loại L/M, tên đơn hàng, mục đích). Đề xuất **chưa có số**.
  - **TP KH của nhà máy đầu mối** duyệt thì LSX mới được phát hành và cấp số STT tại thời điểm duyệt.
    - "TP KH" = tài khoản có chức danh duyệt IO là TP kế hoạch **và** thuộc đúng nhà máy đầu mối. Quản trị viên duyệt thay được khi công tắc ở mục 12.8 đang bật (0040).
  - **Người lập đề xuất không được tự duyệt đề xuất của chính mình**, kể cả khi người đó là TP KH của nhà máy đầu mối (chốt 23/12/2026, 0028).
  - TP KH từ chối thì **bắt buộc ghi lý do**; đề xuất bị từ chối **không tốn số**. Đề xuất đã duyệt / từ chối không xử lý lại.
  - Lưu người tạo, người duyệt / từ chối, thời điểm. Người tạo LSX là người lập đề xuất.
  - Đề xuất không áp dụng cho lệnh F.
- **PO bổ sung:** LSX nguồn 2 hoặc 3 được gắn PO khi khách gửi PO chính thức.
  - Nguồn phát sinh ban đầu **giữ nguyên** (vẫn là Phiếu / chỉ đạo BLĐ); PO hiện thêm là "PO bổ sung".
  - Mỗi lần gắn / đổi PO được ghi vào lịch sử nguồn (giá trị cũ, giá trị mới, người, thời điểm, ghi chú).
  - LSX nguồn PO không gắn PO bổ sung; LSX đã hủy không gắn PO.
- **Lệnh F** lấy nguồn phát sinh của LSX gốc (kể cả số phiếu / mục đích). PO của lệnh F lấy theo LSX gốc nếu bỏ trống.
- **Cách làm trong phần mềm (0027):** cột `lsx_plan.src` (`PO` / `PHIEU` / `BLD`) và các trường theo nguồn, có ràng buộc ở bảng;
  bảng `lsx_proposal` (đề xuất), `lsx_src_log` (lịch sử nguồn); hàm `lsx_proposal_create / _approve / _reject / _list`,
  `lsx_attach_po`, `lsx_src_history`. Màn hình tạo / duyệt làm ở Mốc 5; hiện chỉ có cột "Nguồn" trên màn hình Lệnh.

### 2.2. Dòng sản phẩm

- **Danh mục chuẩn duy nhất (12 dòng):** THUG, CHAS, SMRM, DBUS, TBCN, TBNN, CKXD, LKPT, KDNG, TTRD, DHRO, MOLD.
- **Bảng đối chiếu mã hạng mục cũ → mã chuẩn:**
  - Lưu dạng danh mục để ADMIN sửa được.
  - Bản ban đầu: CHAS→CHAS, CKXD→CKXD, TBCN→TBCN, THUNG→THUG, KDN→KDNG, OXA→LKPT, GHE→LKPT.
- **Khi chuyển dữ liệu cũ:** mã cũ nào chưa có trong bảng đối chiếu thì **liệt kê ra để người dùng quyết định**, không tự đoán.

## 3. Nhà máy đầu mối, BOM và trình tự công đoạn

1. **Mỗi PO có LSX chung** (M / L / F), do **một nhà máy đầu mối** phụ trách.
2. **Mỗi LSX có cây BOM riêng:** chi tiết cha – con, mỗi chi tiết có trình tự công đoạn đi qua các nhà máy.
   - Mỗi LSX khóa một bản BOM riêng. LSX M và LSX L **không dùng chung bản ghi BOM**, kể cả khi nhập từ cùng một file.
3. **Phiên bản BOM** = Lần ban hành và Lần sửa đổi lớn nhất trong file, kèm thời điểm nhập. Giá trị của từng dòng vẫn giữ.
4. **SL/bộ** là số lượng trên 1 sản phẩm hoàn chỉnh (đúng công thức cột AU), **không nhân theo cụm cha**.
5. **Nhà máy của công đoạn:**
   - Lấy theo Danh mục sản xuất, tức `app_settings.stage_groups` (`map`: công đoạn → nhà máy).
   - Loại công đoạn (Sản xuất / Kho / Giao hàng / Bên ngoài) **tự suy từ tên** ("Kho…" → Kho, "Giao hàng" → Giao hàng, "Đóng kiện" → Sản xuất; công đoạn thuộc nhà máy bên ngoài → Bên ngoài), sau đó ADMIN sửa được.
6. **Kho ở bước 1** nghĩa là nhận vật tư hoặc tồn kho, không sinh IO.
   - Ngoại lệ: nếu bước tiếp theo là Kho của **nhà máy khác**, thì đó là đầu mối cấp vật tư cho nhà máy gia công.
   - Trường hợp này được ghi nhận theo **mục 4.5** (BBGH phôi gắn IO, không tính tiền).
7. **Chuyển nhà máy ngầm** vẫn tính là chuyển nhà máy, kèm cảnh báo "thiếu bước Kho nhận" để Kỹ thuật sửa BOM.
   - Chuyển nhà máy ngầm là khi bước cuối của chi tiết con thuộc nhà máy khác với bước đầu của cụm cha.
   - Cách xác định: so nhà máy ở bước cuối của chi tiết con với nhà máy ở bước đầu của cụm cha.
8. **Giải nghĩa các cột BOM:**
   - CNN = Công nông nghiệp
   - CCCD = Cơ cấu chuyên dụng
   - KLM = Kim loại màu
   - KCT = Kết cấu thép
   - TBNC = Thiết bị nâng chuyển
9. **Thay đổi BOM khi LSX đang chạy:**
   - Nhập phiên bản BOM mới rồi so sánh với bản cũ.
   - Liệt kê chi tiết, công đoạn, IO và phôi đã cấp bị ảnh hưởng.
   - Nhà máy đầu mối duyệt điều chỉnh.

## 4. IO (đơn hàng nội bộ giữa các nhà máy)

### 4.1. Ai lập, ai đặt

- **Lập IO:** nhà máy nào cũng được lập IO. IO **luôn gắn với một LSX hoặc một lệnh F**; không có IO mồ côi.
- **Bên đặt** chịu tiền và chịu trách nhiệm với bên nhận. IO được duyệt 5 cấp **tại nhà máy ĐẶT** (mục 4.4).
- **IO thường** (từ điểm chuyển nhà máy trong trình tự công đoạn):
  - Đề xuất **bên đặt là nhà máy đầu mối**.
  - Ví dụ đoạn THCK → NMK: đầu mối đặt IO cho THCK (giao tới NMK) và đặt IO cho NMK.
  - Nhà máy nhận hàng thực tế (NMK) kiểm tra đầu vào và xác nhận nghiệm thu vào IO của THCK; đầu mối xem được kết quả.
  - Lỗi phát hiện ở bước kiểm tra này là lỗi của THCK.
- **IO sửa lỗi** (gắn lệnh F):
  - Đề xuất **bên đặt là nhà máy gây lỗi**, lấy tự động từ nhà máy thực hiện công đoạn lỗi. **Bên nhận là nhà máy xử lý lỗi**.
  - Nhà máy xử lý lỗi xuất hóa đơn cho nhà máy gây lỗi.
  - Ví dụ: LSX đầu mối TBCD, THCK chấn lỗi → THCK đặt IO cho NMK xử lý → NMK xuất hóa đơn cho THCK.
- **Sửa bên đặt:** người lập được sửa bên đặt nếu thực tế khác với đề xuất.
- **Loại IO:** gia công / cung cấp vật tư / trọn gói.
  - Đề xuất loại "cung cấp vật tư" khi cột Nguồn gốc của BOM ghi nhà máy đó là bên Mua ngoài hoặc Phôi thô. Mục "TCT THCK" trong cột Nguồn gốc được hiểu là THCK.
- **Phạm vi một IO:** 1 LSX (hoặc lệnh F) × 1 bên đặt × 1 bên nhận, gồm nhiều dòng chi tiết. Một IO **giao được nhiều lần** (mục 4.5).

### 4.2. Cách tạo IO (không tự sinh)

- **Không có IO nào tự tạo** khi chưa có người bấm nút.
- **Nút "+ Tạo IO":** nằm trên từng dòng LSX ở danh sách Lệnh sản xuất. Bấm vào thì mở cửa sổ tạo IO, **đề xuất sẵn** từ trình tự công đoạn của LSX đó:
  - Liệt kê các nhà máy cần đặt, theo các điểm chuyển nhà máy.
  - Mỗi nhà máy kèm danh sách chi tiết đã điền sẵn: mã, tên, số lượng, công đoạn.
  - Bên đặt, bên nhận và loại IO được đề xuất theo mục 4.1: đầu mối đặt; riêng trên lệnh F thì nhà máy gây lỗi đặt.
- **Người dùng làm tiếp:**
  - Chọn nhà máy cần tạo IO.
  - Bỏ hoặc thêm dòng.
  - Nhập ngày cần và đơn giá (không bắt buộc).
  - Bấm **Lưu nháp** hoặc **Trình duyệt**.
- **Chống đặt trùng:** chi tiết đã nằm trong IO khác (chưa hủy) được đánh dấu "đã có IO" và **mặc định không chọn**.
- **IO trống:** có nút tạo IO trống, không có đề xuất, dùng cho việc phát sinh ngoài BOM.

### 4.3. Nhà máy nhận IO

- **Người xử lý:** TP kế hoạch của nhà máy nhận.
- **Ba lựa chọn:**
  - **Chấp nhận**
  - **Từ chối**, bắt buộc ghi lý do
  - **Đề xuất ngày khác**
- **Khi ngày đề xuất hoặc ngày cam kết trễ hơn ngày cần:** TP kế hoạch nhà máy đặt quyết định chấp nhận ngày mới, hoặc hủy IO để đặt nơi khác.
- **Hiển thị:** ngày cam kết trễ hơn ngày cần thì hiện "Cam kết trễ X ngày".

### 4.4. Duyệt IO 5 cấp (tuần tự, tại nhà máy ĐẶT)

Áp dụng cho mọi bên đặt, dù là đầu mối hay nhà máy gây lỗi.

1. Chuyên viên kế hoạch **lập**
2. TBP kế hoạch **ký nháy**
3. TP kế hoạch **kiểm tra**
4. Kế toán nhà máy **ký**
5. Lãnh đạo **duyệt**

- **Lưu vết:** mỗi cấp lưu người ký, thời gian và ý kiến.
- **Trả lại:** IO quay về người lập, kèm lý do.
- **Sau khi duyệt xong:**
  - IO bị **khóa**.
  - Muốn sửa thì phải tạo **lần sửa đổi** và trình duyệt lại từ đầu.
- **Gia công trước khi duyệt xong:**
  - Khi gấp, TP kế hoạch bên đặt được bấm **"Cho phép bắt đầu gia công trước"**.
  - Việc duyệt vẫn tiếp tục như bình thường.
- **Kỹ thuật:** dùng lại cơ chế E-Sign của hệ thống cũ nếu phù hợp.

### 4.5. IO gia công có cấp phôi

Theo quy trình thực tế:

1. **Lập IO trước**, ngay lúc đặt hàng. IO ghi rõ: LSX, chi tiết, công đoạn, số lượng, ngày cần, loại "gia công", và danh sách phôi / vật tư do bên đặt cấp.
2. **"Biên bản giao hàng (phôi)":** bên đặt giao phôi cho nhà máy gia công. Biên bản gắn với IO, **KHÔNG xuất hóa đơn**.
3. **"Biên bản giao hàng (thành phẩm)":** nhà máy gia công trả hàng. Biên bản gắn với IO; bên đặt kiểm tra và ghi số lượng đạt / lỗi.
4. **Hóa đơn:** nhà máy gia công xuất cho bên đặt, căn cứ biên bản thành phẩm, theo số lượng đạt, **chỉ tính tiền công**.
5. **Giao nhiều lần:** một IO giao được nhiều lần (lần 1, lần 2…), mỗi lần một biên bản.
6. **Đối chiếu:** số phôi đã nhận = thành phẩm trả về đạt + lỗi. Phần mềm hiển thị phần chênh lệch.

- **Kỹ thuật:** dùng lại chức năng BBGH theo lô của hệ thống cũ nếu phù hợp.
- **Hao hụt:** chưa áp dụng. Chỉ hiển thị chênh lệch, chưa có ngưỡng cảnh báo.

### 4.6. Đơn giá IO

- **Không bắt buộc.**
- **"Tình trạng giá"** có ba giá trị: **Đã có giá / Báo giá song song / Báo giá sau**.
- **Người điền giá:** Chuyên viên kế hoạch. Bộ phận giá thành tính giá bên ngoài phần mềm.
- **IO chưa có giá** vẫn được lập, duyệt, gia công và giao nhận bình thường.
- **Chỉ bắt buộc có giá** khi IO được đánh dấu **"đủ điều kiện xuất hóa đơn"**.

### 4.7. Trạng thái IO (đã có trong phần mềm)

- **"Chờ xác nhận":** thay cho nhãn cũ "Chờ tiếp nhận".
- **"Nghiệm thu không đạt":** IO ở trạng thái này **không** được coi là hoàn thành, kể cả khi đã có ngày giao.

## 5. Lệnh F (lỗi)

- **Gắn với:** LSX gốc + chi tiết + công đoạn lỗi.
- **Nhà máy gây lỗi** được lấy tự động: là nhà máy thực hiện công đoạn lỗi. Nhà máy này **chịu toàn bộ chi phí**.
- **Chi phí:** phần mềm **KHÔNG tính chi phí**. Chỉ có ô ghi chú và đính kèm file chi phí do kế toán xác định.
- **Tiến độ PO:** lệnh F **không tính** vào tiến độ PO.
- **Nguồn tạo:** phiếu lỗi QC (chức năng của hệ thống cũ) có thể sinh lệnh F.
- **IO sửa lỗi:** theo mục 4.1. Phân hệ IO chưa làm: phần mềm chỉ gắn nhãn "Cần IO sửa lỗi" khi nhà máy gây lỗi khác nhà máy đầu mối.

### 5.1. Lập lệnh F (0050)

- **Lập từ:** nút "Lập lệnh làm lại (F)" ở trang LSX gốc, hoặc thẻ "Lệnh F – làm lại hàng lỗi" ở form Tạo LSX (chọn F ở ô Loại lệnh cũng vào form này). Phiếu lỗi QC sau này dùng chung hàm `lsx_f_tao` (khi đó QC **không được trừ số lần nữa**).
- **LSX gốc:** L hoặc M đã phát hành, đang chạy. Lệnh F lấy theo LSX gốc: nhà máy đầu mối, PO, nguồn, dòng sản phẩm.
- **Chi tiết lỗi:** một chi tiết trong BOM LSX gốc (chọn, tìm hoặc quét QR). Với cụm, chỉ làm lại đúng dòng được chọn, không kéo theo chi tiết con.
- **Công đoạn:** phát hiện lỗi và gây lỗi (gây lỗi đứng trước hoặc trùng phát hiện trong chuỗi bước của chi tiết). **SL lỗi ≤ số đã làm tại công đoạn gây lỗi.**
- **Cách làm lại:** làm mới từ phôi, hoặc sửa từ công đoạn X (X không được sau công đoạn gây lỗi). Các bước quét của lệnh F đi từ bước bắt đầu đến công đoạn xa nhất phải làm lại.
- **Nguyên nhân:** Con người / Máy móc, đồ gá / Vật tư / Phương pháp / Bản vẽ, thiết kế / Khác; kèm mô tả, tệp đính kèm, ghi chú chi phí.
- **Hạn:** mặc định là ngày LSX gốc cần chi tiết cho bước kế tiếp (không trước hôm nay).
- **Cấp số và phát hành ngay**, không qua đề xuất hay duyệt (thanh tiến trình: Lập → Phát hành ngay → Sản xuất → Hoàn thành). TP kế hoạch nhà máy đầu mối thấy thông báo ở danh sách LSX.
- **Ưu tiên cao:** đứng đầu Gantt, đánh dấu "Ưu tiên" ở cân tải.
- **SL của lệnh F không sửa được.** Lập nhầm thì hủy và lập lại.

### 5.2. Số của LSX gốc

- **Khi lập F:** số đã làm của chi tiết lỗi ở LSX gốc bị trừ từ bước bắt đầu làm lại (cơ chế như phiếu lỗi: ghi số âm, rút phần bàn giao đang chờ).
- **Khi F làm xong** (bước cuối đủ số): tự cộng trả cho LSX gốc. Hoàn tác lần quét thì trừ lại.
- **Hủy lệnh F:** coi như lập nhầm, cộng trả.
- **Cảnh báo:** LSX gốc hiện số lệnh F đang làm; hạn hoặc tiến độ F vượt ngày LSX gốc cần thì cảnh báo trễ.

### 5.3. Đơn hàng và báo cáo

- Lệnh F **không trừ SL đơn hàng** và không tính vào giai đoạn, tiến độ PO. Bảng chọn PO hiện "Làm lại: y chi tiết".
- **Báo cáo lỗi** (Kế hoạch → Theo dõi): số lệnh và SL làm lại theo nhà máy gây lỗi × nguyên nhân, công đoạn gây lỗi, tháng; không kể lệnh đã hủy.

## 6. Tiến độ và cảnh báo

- **Nguồn dữ liệu:** tiến độ lấy từ **quét QR theo từng công đoạn** (chức năng của hệ thống cũ).
- **Tiến độ LSX / PO tự tính**, không nhập tay.
- **Cách tính % LSX** (từ quyết định LSX chung, sẽ kiểm lại khi làm Mốc 5):
  - Đóng kiện **có tính**.
  - Giao hàng **không tính** vào %, mà là một mốc riêng (đánh dấu đã giao).
  - Bước Kho không tính.
  - Trọng số của mỗi chi tiết theo khối lượng KL/ĐH; nếu bằng 0 thì dùng SL/ĐH. Các bước trong một chi tiết chia đều.
  - Bước bên ngoài **có tính**, và hoàn thành khi nhận hàng về.
  - Các quy tắc này đặt ở **một chỗ** trong code để dễ chỉnh.
- **Tiến độ chuẩn bị** hiển thị riêng, không gộp vào % LSX.
- **Cảnh báo trễ và nguy cơ trễ:** dùng logic `src/lib/delay-utils.ts` đã làm.
  - Ngưỡng nguy cơ: còn ≤ 7 ngày đến hạn mà tiến độ < 80%, hoặc tiến độ kế hoạch trừ tiến độ thực tế > 15 điểm %.
  - Ngưỡng đặt bằng hằng số `DELAY_RULES`.
  - IO tính trễ theo ngày cần.

## 6a. Quét QR, chuyển giao, hoàn tác (Mốc 2; chốt 23/12/2026, migration 0030)

Làm **giống hệt hệ thống cũ** (bản vá 0021 PHẦN 2 "Bước trước tự hoàn thành theo bước sau" và hàm `v81_open`), áp dụng cho **mọi lần chuyển, kể cả khác nhà máy**. Dùng lại bảng và hàm cũ (`progress`, `handover`, `save_scans`, `confirm_handovers`, `return_handovers`, `undo_scan`, `resolve_scan`, `ecum_steps`…).

- **Quét ở công đoạn nào thì ghi số làm xong ở công đoạn đó.** Công đoạn phải có trong trình tự của chi tiết (`items.steps`).
- **Không chặn nhảy cóc.** Công đoạn sau ghi được kể cả khi công đoạn trước chưa báo.
- **Lũy kế hiệu lực** của bước k = lớn nhất (số đã báo của bước k, của mọi bước sau k); chi tiết thuộc cụm còn tính theo cụm cha.
  - Ví dụ: Hàn báo 5/10, Cắt Laser chưa báo → Cắt Laser tính 5/10. Bước trước đã báo nhiều hơn thì giữ số của nó.
  - Phần tự bù hiện ghi chú **"theo công đoạn sau"** (màn hình Quét, cột "Tự bù" ở Báo cáo) để Kế hoạch biết bước nào quên quét.
  - Bước đã tự xong theo công đoạn sau thì khi quét máy chủ báo "đã đủ".
  - Áp dụng cho: Tổng quan, Báo cáo tiến độ, Lệnh & In QR, màn hình Quét, danh sách chờ nhận.
  - **Không áp dụng** cho: dòng tiến độ, Lịch sử quét, sản lượng theo ngày, và sau này BBGH, QC, hóa đơn — những thứ này tính theo số báo / giao nhận thật. Tự bù không tạo dòng tiến độ.
- **Chặn khi ghi** (theo số đã báo thật): không vượt SL/ĐH, số lượng phải lớn hơn 0. Hai người quét cùng lúc không cộng sai (máy chủ khóa theo chi tiết, công đoạn, lần).
- **Chuyển giao:** mọi lần ghi tiến độ đều tạo **dòng chờ nhận** cho công đoạn kế tiếp.
  - Công đoạn sau **Xác nhận** (ghi tiến độ của mình, không cần quét lại) hoặc **Trả lại** kèm lý do bắt buộc (trừ số của công đoạn trước).
  - Dòng chờ nhận **tự đóng** khi bước nhận đã đủ theo lũy kế hiệu lực (kể cả khi đủ nhờ tự bù).
  - Loại chuyển giao chỉ để hiển thị và lọc: **Chuyển nhà máy** (hai nhà máy nội bộ khác nhau, ví dụ Chấn THCK → Kho TBCD), **Bước bên ngoài**, **THCK ↔ Xưởng Dân dụng** (ghi giao nhận nhưng không tính là chuyển nhà máy), **Cùng xưởng**. BBGH và ký điện tử để Mốc 4.
- **Hoàn tác** (giữ nguyên hệ thống cũ, quyền `scan.d`): chỉ dòng của chính mình, trong **10 phút**, khi dòng chờ nhận của lần ghi đó chưa được công đoạn kế tiếp xác nhận / trả lại, chưa có BBGH hay phiếu QC.
  - Hoàn tác bước sau thì bước trước **tự trở về số của nó** (lũy kế hiệu lực tính lại), dòng chờ nhận đã tự đóng sẽ mở lại. Vì vậy không có chặn thêm theo trình tự.
- **Nhãn QR cũ quét được:** nhãn ghi mã LSX cũ (`items.lsx_old`, dạng `HẠNG_MỤC.STT/THÁNG`) được đổi sang mã mới (`scan_code_new`) khi khớp đúng một chi tiết theo LSX cũ + mục + mã chi tiết.
- **Đơn vị đếm trễ hạn:**
  - Tổng quan sản xuất đếm theo **LSX** (mục “Tổng quan sản xuất 3 tầng” ở cuối tài liệu), không đếm theo mã chi tiết.
  - Báo cáo đếm **lượt công đoạn trễ hạn**: mỗi chi tiết ở mỗi công đoạn là một lượt.
  - Hạn của công đoạn là hạn công đoạn, nếu không có thì là hạn giao.

## 6b. Nhà máy theo dõi chi tiết (chốt 23/12/2026, migration 0030)

- Giai đoạn này chỉ quản lý **3 nhà máy THCK, NMK, TBCD**. Danh sách nằm ở cấu hình `app_settings` khóa `tracked_plants` (mặc định `["THCK","NMK","TBCD"]`). Quản trị viên đổi bằng `track_plants_put('["THCK","NMK","TBCD"]')`, chỉ nhận nhà máy nội bộ đang dùng; bật thêm nhà máy không phải sửa code.
- **Không xóa** các bước bên ngoài (NMKHAC, NCC, KTV, SMRM…) khỏi trình tự công đoạn.
- Hàng đang ở bước bên ngoài **tính vào tiến độ của nhà máy gửi đi** (bước của nhà máy theo dõi gần nhất phía trước; không có thì phía sau). Hàng gửi về vẫn hiện ở "Hàng đang chờ nhận" của nhà máy nhận lại.
- **Tổng quan:** chỉ hiện thẻ các nhà máy theo dõi.
- **Ô lọc nhà máy** ở Báo cáo, Lịch sử, Chuyển giao: chỉ các nhà máy theo dõi và một mục chung **"Bên ngoài"** (mọi đơn vị không theo dõi).

## 7. Dừng, tiếp tục, hủy LSX (hủy hoặc giảm số lượng giữa chừng)

1. **Dừng sản xuất:** TP kế hoạch nhà máy đầu mối bấm "Dừng sản xuất" trên LSX, **bắt buộc ghi lý do**.
2. **IO liên quan** tự chuyển sang **tạm dừng**, và nhà máy gia công nhận được thông báo.
3. **Ảnh chụp số liệu:** phần mềm tự lưu thống kê tiến độ tại thời điểm dừng, gồm:
   - số lượng hoàn thành từng công đoạn;
   - phôi đã cấp;
   - hàng đã giao nhận.
4. **Cập nhật** BOM / số lượng mới.
5. **Chọn tiếp:**
   - **"Tiếp tục sản xuất":** số lượng IO được điều chỉnh theo.
   - **"Hủy sản xuất":** IO chuyển sang trạng thái hủy, số liệu đã làm vẫn được giữ.

## 8. Dữ liệu demo và dữ liệu cũ

- **Dữ liệu demo:** chỉ là seed SQL trên Supabase thử nghiệm (`supabase/seed/`). Không chạy trên máy chủ thật.
- **Dữ liệu Firestore cũ:** chỉ là demo, **không chuyển**.
- **Dữ liệu hệ thống "Tiến độ SX" cũ:** sẽ chuyển sau (Mốc 8), chỉ khi người dùng cho phép, và luôn chạy thử trước.

## 9. Các quyết định cũ đã được thay (để tra cứu)

| Quyết định cũ (LSX chung, 22/12/2026) | Thay bằng |
|---|---|
| LSX luôn gắn với một PO khách hàng, bắt buộc có PO (0025, 23/12/2026) | Mỗi LSX có đúng 1 trong 3 nguồn phát sinh: PO khách hàng / Phiếu yêu cầu BLĐ đã duyệt / Chỉ đạo BLĐ qua Đề xuất LSX do TP KH đầu mối duyệt; PO gắn bổ sung sau (mục 2.1a, chốt 23/12/2026) |
| Chỉ nhà máy đầu mối được đặt IO | Nhà máy nào cũng được lập IO; đầu mối chỉ là bên đặt **được đề xuất** (mục 4.1) |
| Mỗi IO = 1 LSX × 1 nhà máy thực hiện × **1 đợt giao** | Một IO giao được nhiều lần, mỗi lần một biên bản (mục 4.5) |
| Phiếu cấp vật tư gia công là chứng từ riêng | BBGH (phôi) gắn với IO, không xuất hóa đơn (mục 4.5) |
| IO tự sinh từ điểm chuyển nhà máy | Chỉ **đề xuất** khi người dùng bấm "+ Tạo IO" (mục 4.2) |
| Bảng ánh xạ tiêu đề BOM → mã công đoạn chuẩn (`process-stages.ts`), nhập BOM ở trình duyệt | Dùng danh mục công đoạn + `stage_alias` và `import_bom` của hệ thống cũ |
| File BOM_DEMO / BOM_DEMO_OK.xlsx, dữ liệu mẫu 10 PO trong `mock-data.ts` | Seed SQL trên Supabase thử nghiệm |
| Giữ dữ liệu Firestore cũ, gắn nhãn "kiểu cũ" | Bỏ Firebase; dữ liệu Firestore không chuyển |
| Chặn nhảy cóc công đoạn; bước nhận hàng từ nhà máy khác / bên ngoài / THCK ↔ Xưởng Dân dụng không quét thẳng, phải nhận qua Chuyển giao; chặn hoàn tác làm công đoạn trước ít hơn công đoạn sau (0029, Mốc 2) | Giống hệt hệ thống cũ: không chặn nhảy cóc, bước trước tự bù theo công đoạn sau, mọi bước quét thẳng được, chặn vượt SL/ĐH theo số báo thật; hoàn tác như cũ (mục 6a, chốt 23/12/2026, 0030) |
| Trạng thái PO 4 bước: Tiếp nhận → Đang sản xuất → Đang giao → Hoàn thành (Mốc 4, 0032) | **Vòng đời 6 giai đoạn**, tự tính từ dữ liệu, chỉnh tay được kèm lý do (mục 10.8, chốt 23/12/2026, 0035) |
| Khối "TCT Thiết bị Cơ khí Dân dụng" là mã công đoạn riêng `THCK.DD_*` trong `process-stages.ts` | Vẫn thuộc THCK, đặt là **Xưởng Dân dụng** (`DD`), dùng công đoạn trong danh mục chung; chuyển với THCK không lập IO (mục 1, chốt 22/12/2026) |

## 10. Quản trị đơn hàng (phân hệ 1; chốt 23/12/2026)

Đã làm ở Mốc 4 (migration 0032).

### 10.1. Số PO
- Lưu **số PO của khách**, không trùng trong cùng một khách. Phần mềm **không cấp mã riêng**.

### 10.2. Người nhập và quyền xem giá trị tiền
- **Người nhập PO:** chức danh mới **"CV kế hoạch quản trị đơn hàng"**.
- **Giá trị tiền** xem theo quyền riêng **`po.gia`**. Ai không có quyền thì **ẩn mọi số tiền**: màn hình, dashboard, xuất Excel, và **hàm SQL cũng không trả về**.

### 10.3. Hạng mục PO và quan hệ với LSX
- Một PO có **1 hoặc nhiều hạng mục** (sản phẩm): tên, mã (nếu có), số lượng, ĐVT, đơn giá, hạn giao.
- **LSX ↔ hạng mục là quan hệ nhiều – nhiều:**
  - Một LSX gồm nhiều hạng mục của **cùng 1 PO** (không trộn PO khác). **Ngoại lệ: LSX gom theo tuần (mục 13)**.
  - Một hạng mục có thể thuộc nhiều LSX (M / L / F).
- Có **bảng nối** LSX ↔ hạng mục (`po_line`), kèm số lượng.
- Tổng số lượng các LSX **L** của một hạng mục **được phép vượt** số lượng PO, nhưng phải có lý do và TP kế hoạch duyệt (mục 12.11).

### 10.4. Tiền tệ
- PO và hạng mục có **2 trường giá trị riêng: USD và VNĐ**. Không bắt buộc điền cả hai.
- **Không tự quy đổi.** Báo cáo hiện tổng theo từng loại tiền.

### 10.5. Danh mục khách hàng
- Danh mục dạng **cây nhiều cấp**. Quản trị viên thêm, sửa, đổi tên, sắp xếp nhánh, không phải sửa code.
- **Cây khởi tạo:**
  - Khách hàng kinh doanh ngoài
    - KH xuất khẩu: Thị trường Mỹ, Thị trường Âu – Á, Thị trường Úc
    - KH trong nước: Miền Bắc, Miền Trung, Miền Nam
  - Khách hàng trong hệ thống THACO
    - THACO AUTO: Thaco Tải, Thaco Bus, Thaco Mazda, Thaco KIA, Thaco Luxury car
    - THACO ID: Thaco Kính, Thaco M&E, Thaco Nhíp
    - THACO AGRI, THISO, THILOGI, THADICO
- Khách hàng gắn vào một nút của cây; một nút cũng có thể chính là khách hàng (ví dụ Thaco Tải, THISO).
- **Thông tin khách:** mã, tên, MST, địa chỉ, **nhiều người liên hệ** (tên, chức vụ, điện thoại, email); người đầu danh sách là liên hệ chính.
- Xuất khẩu / trong nước, thị trường / miền, tập đoàn **suy ra từ vị trí trên cây**, không nhập lại.
- **Cây gồm 2 loại mục: nhóm và khách hàng; khách hàng luôn là cấp cuối.** Mỗi khách gắn vào một nhóm. Không còn kiểu "khách chính là nhánh" (Thaco Tải, THISO… là khách hàng).
- Mã khách để trống thì phần mềm tự đặt theo tên (bỏ dấu, chữ hoa, tối đa 12 ký tự; trùng thì thêm số).
- Thêm / sửa khách: người có quyền lập / sửa PO. Sửa cây nhóm và xóa khách: quản trị viên. Khách đã có PO không xóa được, chỉ ngừng giao dịch.
- **Dữ liệu demo** mang cờ `is_demo` (khách, PO, người liên hệ). Nút **"Xóa toàn bộ dữ liệu demo"** (quản trị viên, Tổng quan đơn hàng › Thiết lập) xóa khách demo cùng mọi PO, BBGH, hồ sơ của họ, PO demo đặt cho khách thật và LSX demo; khách thật được giữ.
- Báo cáo và dashboard đơn hàng lọc, cộng theo **mọi cấp** của cây.
- Khách trong hệ thống THACO đặt hàng bằng **PO** như khách ngoài, **không phải IO** (IO chỉ giữa THCK, NMK, TBCD).

### 10.6. Báo giá
- Báo giá đơn giản: **lập → gửi → khách chấp nhận / từ chối**. Chấp nhận thì chuyển thành PO.
- Chưa duyệt nhiều cấp, chưa có mẫu in.
- **Tạm chưa dùng** (23/12/2026): menu hiện mờ, không thao tác được, dashboard không tính. Giữ nguyên dữ liệu, bảng, hàm; **chỉ quản trị viên** bật lại (Tổng quan đơn hàng › Thiết lập).

### 10.7. Giao hàng cho khách bằng biên bản giao hàng (BBGH giao khách)
- PO chia **đợt giao**, mỗi đợt có hạn riêng. **Đúng hạn tính theo hạn từng đợt.**
- BBGH giao khách do chức danh mới **"Nhân viên cung ứng vật tư"** (nhân viên kho vật tư) lập, ghi: PO, các hạng mục và số lượng, ngày giao, đợt giao, số chứng từ, hồ sơ đính kèm.
- **Lưu nháp được.** Nháp chỉ người lập thấy, **không giữ chỗ số lượng**; bấm "Gửi kiểm tra" mới vào quy trình. Biên bản đang chờ kiểm tra không quay về nháp.
- Ghi thêm **thông tin vận chuyển** (không bắt buộc): biển số xe, tài xế, người nhận bên khách, địa điểm giao.
- **In** theo mẫu: bên giao (nhà máy đầu mối) / bên nhận (khách), bảng hạng mục, 3 ô ký Bên giao, Bên nhận, Duyệt. Bản chưa duyệt in kèm dòng "BẢN CHƯA DUYỆT".
- **3 bước tuần tự: Lập → Kiểm tra → Duyệt.**
  - Kiểm tra: tạm là Trưởng bộ phận cung ứng vật tư. Duyệt: tạm là TP kế hoạch nhà máy đầu mối.
  - Ai kiểm tra / duyệt cấu hình được theo chức danh trong phân quyền.
  - Từ chối ở bước nào thì ghi lý do, trả về người lập. Duyệt xong thì khóa.
  - Người lập không tự kiểm tra / duyệt BBGH của mình (ngoại lệ: Quản trị viên duyệt thay, mục 12.8).
- **Chỉ BBGH đã duyệt mới tính là đã giao.** Không cho giao vượt số lượng hạng mục còn lại của PO.
- Dùng **chung một mô hình BBGH** với BBGH nội bộ của IO (phân hệ 4), phân biệt bằng loại "giao khách" / "giao nội bộ". Mốc 4 ký 3 bước ngay trong phần mềm; khi làm E-Sign dùng chung thì chuyển sang E-Sign.
- Số đã làm xong ở công đoạn cuối (phân hệ Tiến độ) chỉ để **gợi ý "sẵn sàng giao"**, không tính là đã giao.

### 10.8. Vòng đời PO 6 giai đoạn (chốt 23/12/2026, migration 0035)
**Tiếp nhận PO → Chuẩn bị KT & Vật tư → Đang sản xuất → Nghiệm thu / Đóng gói → Đang giao hàng → Hoàn thành**, cộng "Tạm dừng", "Hủy".

Tự xác định từ dữ liệu thật, xét từ dưới lên (điều kiện đầu tiên đúng thì lấy):

| Giai đoạn | Điều kiện |
|---|---|
| Hoàn thành | Giao đủ mọi hạng mục (BBGH đã duyệt) |
| Đang giao hàng | Có BBGH đã duyệt nhưng chưa giao đủ |
| Nghiệm thu / Đóng gói | Mọi LSX của PO (không hủy) đều có chi tiết, và mọi chi tiết đã đủ số lượng ở công đoạn cuối |
| Đang sản xuất | Đã có ít nhất một lần quét tiến độ trên chi tiết của PO |
| Chuẩn bị KT & Vật tư | Đã có LSX nhưng chưa có lần quét nào |
| Tiếp nhận PO | Chưa có LSX |

- Người có quyền **`po.s`** được **chỉnh tay giai đoạn**, bắt buộc lý do, ghi nhật ký. Khi dữ liệu thay đổi làm giai đoạn tự tính khác lúc chỉnh thì phần mềm **gợi ý quay về giai đoạn tự tính** (không tự đổi).
- "Tạm dừng", "Hủy" chọn tay, bắt buộc lý do; khi đó hiện thay cho giai đoạn.
- Ngày vào giai đoạn: ngày nhận PO, ngày lập LSX đầu tiên, lần quét đầu tiên, lần quét cuối cùng khi đã xong, BBGH duyệt đầu tiên, BBGH duyệt cuối cùng khi giao đủ; giai đoạn chỉnh tay lấy ngày chỉnh.
- Trễ hạn là cảnh báo, không phải giai đoạn.

### 10.9. Sửa PO khi đã có LSX
- Mọi lần sửa ghi nhật ký.
- Đổi hạn **chỉ thông báo** cho người phụ trách LSX.
- Giảm số lượng hoặc hủy PO phải đi qua **Dừng / hủy LSX** (phân hệ 2).

### 10.10. Hồ sơ đính kèm (PO, báo giá, BBGH, trao đổi khách)
- Cho phép **cả tải file lên lẫn dán đường link**.
- File lưu trên Supabase Storage, bucket **riêng tư**, quyền xem theo quyền xem PO (RLS), mở bằng link có hạn dùng.
- Chỉ nhận PDF, JPG, PNG, XLSX, DOCX; tối đa 10 MB / file; ảnh tự nén trước khi tải lên.
- Quản trị viên thấy dung lượng đã dùng / 1 GB; cảnh báo khi vượt 80%.
- Cấu hình giới hạn gom vào một chỗ để khi cài máy chủ công ty thì nới ra.

### 10.11. Nhập PO từ Excel
- **"Tải file mẫu":** file Excel có sheet hướng dẫn và sheet dữ liệu (PO, khách hàng theo mã, hạng mục, số lượng, ĐVT, đơn giá USD / VNĐ, đợt giao và hạn giao), có danh sách thả xuống cho khách hàng, ĐVT.
- **"Nhập từ Excel":** đọc file, xem trước, báo lỗi từng dòng (thiếu trường bắt buộc, khách không có trong danh mục, số PO trùng trong cùng khách, số lượng / ngày sai định dạng). Chỉ lưu khi hết lỗi hoặc người dùng chọn bỏ qua dòng lỗi. Ghi nhật ký người nhập.

### 10.12. LSX nguồn PO
- Bắt buộc **chọn PO đã nhập** và chọn các hạng mục của PO đó.
- LSX cũ chỉ có số PO thì tự ghép theo số PO.

### 10.13. Cảnh báo trễ
- Giữ ngưỡng cũ: còn 7 ngày mà tiến độ dưới 80%, hoặc chậm hơn kế hoạch 15 điểm. Quản trị viên chỉnh được.

### 10.14. Trao đổi với khách
- Ghi chú theo PO, có người và ngày.

### 10.15. Ngày, người phụ trách, chỉ đạo của PO (chốt 23/12/2026, migration 0035)
- **Ngày đặt hàng** (ngày ghi trên PO của khách, bắt buộc) và **Ngày nhận PO** (mặc định hôm nhập).
- **Hạn giao theo hợp đồng** (cấp PO, không bắt buộc; bỏ trống thì hiện hạn muộn nhất của hạng mục). Hạn từng đợt giữ như cũ; cảnh báo trễ vẫn tính theo đợt.
- **Ngày giao thực tế** tự lấy: ngày giao của BBGH đã duyệt cuối cùng khi đã giao đủ. Không nhập tay.
- **NV kinh doanh phụ trách:** chọn từ Nhân sự, hoặc gõ tên nếu người đó chưa có tài khoản; sau này sửa PO để gắn lại tài khoản.
- **CV kế hoạch quản trị đơn hàng phụ trách:** chọn từ Nhân sự có chức danh "CV kế hoạch quản trị đơn hàng"; mặc định là người nhập PO.
- **Chỉ đạo kế hoạch / lưu ý:** văn bản ngắn, tối đa 1.000 ký tự.
- File Excel mẫu có đủ các cột này; NV kinh doanh ghi MSNV hoặc tên, CV kế hoạch ghi MSNV.

### 10.16. Nhà máy phối hợp
- Suy ra từ trình tự công đoạn của các chi tiết trong các LSX của PO: mọi nhà máy xuất hiện trong trình tự, trừ nhà máy đầu mối. Không nhập tay.

### 10.17. Bất cập & Rủi ro của PO
- Mỗi vấn đề: nội dung, mức độ (Thấp / Trung bình / Cao), người xử lý (chọn từ Nhân sự hoặc gõ tên), hạn xử lý, trạng thái (Mở / Đang xử lý / Đã xong), ghi chú.
- Người có quyền lập hoặc sửa PO (`po.t`, `po.s`) ghi và cập nhật; không xóa, đóng bằng trạng thái "Đã xong". Mọi lần ghi có nhật ký.

### 10.18. NM đầu mối chỉ đứng pháp nhân, không sản xuất (chốt 24/12/2026, migration 0037)
- PO có trường đánh dấu **"NM đầu mối chỉ đứng pháp nhân, không sản xuất"**, mặc định **không** đánh dấu. Nhập ở form tạo / sửa PO và khi nhập Excel (cột `NM chỉ đứng pháp nhân (x)`).
- PO được đánh dấu hiện nhãn "Chỉ đứng pháp nhân" ở danh sách và chi tiết PO; thẻ "Chuỗi 3 nhà máy tham gia" ghi rõ, ví dụ "TBCD: chỉ đứng pháp nhân, không sản xuất".
- Ảnh hưởng tới số đếm: xem mục 11.2.

### 10.19. LSX và IO của PO "chỉ đứng pháp nhân" (chốt 24/12/2026, migration 0038)
- **Luồng chuẩn:** nhà máy pháp nhân (ví dụ TBCD) lập **IO trọn gói** đặt **một** nhà máy sản xuất chính (THCK hoặc NMK). LSX phát sinh tại nhà máy sản xuất chính, mang mã nhà máy đó (ví dụ `THCK-LKPT-202612-0008-L`), gắn với PO gốc + hạng mục PO + IO.
- Nhà máy cùng làm khác (ví dụ NMK) **không mở LSX riêng**: làm công đoạn của mình trong LSX đó và nhận **IO gia công** từ nhà máy sản xuất chính.
- **Ngoại lệ:** PO có nhiều hạng mục tách bạch, mỗi hạng mục do một nhà máy làm trọn → nhà máy pháp nhân đặt nhiều IO, mỗi nhà máy sản xuất mở LSX riêng cho hạng mục của mình (mỗi LSX vẫn chỉ gồm hạng mục của cùng 1 PO).
- **Máy chủ chặn:** LSX của PO này không được mang mã nhà máy pháp nhân (bắt buộc chọn nhà máy sản xuất); một hạng mục không nằm trong LSX của hai nhà máy (trừ lệnh F); không đánh dấu được PO đã có LSX trái quy tắc.
- **Trước khi có phân hệ IO:** LSX hiện nhãn "Chờ IO từ <nhà máy pháp nhân>".
- **Khi có phân hệ IO:** LSX loại này phải gắn IO **đã duyệt** mới được phát hành; TP KH nhà máy sản xuất có quyền **"cho phép sản xuất trước"** (bắt buộc ghi lý do, có nhật ký).
- **Số liệu:** PO, giá trị, giao khách tính cho nhà máy pháp nhân; LSX, tiến độ sản xuất tính cho nhà máy sản xuất.
- **PO khác:** LSX mặc định mang mã nhà máy chủ trì PO.

## 11. Khối chung, số liệu tách theo nhà máy (bắt buộc cho mọi phân hệ; chốt 23/12/2026, migration 0036)

### 11.1. Phạm vi xem
- Mọi trang có số liệu có thanh phạm vi **Toàn khối | THCK | NMK | TBCD**. Lựa chọn giữ nguyên khi chuyển trang, chuyển phân hệ (lưu theo người dùng trên máy).
- Mặc định: thuộc nhà máy nào thì thấy nhà máy đó; người thuộc Khối thấy Toàn khối.
- Được xem nhà máy nào: quản trị viên xem tất cả; còn lại theo **phạm vi được cấp riêng** (`profiles.xem_nm`, cấp ở trang Nhân sự); không cấp riêng thì theo nhà máy của người dùng (Khối = cả 3).
- **Toàn khối** chỉ dành cho người được xem đủ 3 nhà máy (người xem 2 nhà máy không có, để không suy ra số của nhà máy còn lại).
- **Máy chủ kiểm**: các hàm đọc đơn hàng chỉ trả dữ liệu trong phạm vi; không ghi được PO, báo giá, BBGH, bất cập, trao đổi, tệp của nhà máy ngoài phạm vi.
- Chứng từ đơn hàng thuộc **nhà máy chủ trì**: nhà máy chỉ tham gia công đoạn không mở được PO của nhà máy chủ trì (chỉ thấy số đếm "PO có tham gia").

### 11.2. Cách tính
- Số PO, giá trị PO, giao đúng hạn, BBGH, bất cập, số lượng còn phải giao tính cho **nhà máy chủ trì**, nên 3 nhà máy cộng đúng bằng Toàn khối. Không tính PO hủy. Không cộng lẫn USD và VNĐ.
- **PO có tham gia** (PO đang mở, sửa 24/12/2026, migration 0037) = PO nhà máy đó **chủ trì** (kể cả PO chưa có LSX), **trừ** PO đánh dấu "chỉ đứng pháp nhân", **cộng** PO có ít nhất một công đoạn của nhà máy đó trong LSX của PO; không đếm trùng. Luôn ≥ số PO chủ trì trừ số PO "chỉ đứng pháp nhân". **Không cộng thành tổng khối.**
- PO "chỉ đứng pháp nhân" (mục 10.18) **vẫn tính** số PO, giá trị PO, giao đúng hạn, BBGH cho nhà máy chủ trì.
- Sau này khi có IO: thêm **Giá trị gia công nội bộ** theo nhà máy thực hiện.
- Sản xuất: đơn vị đếm là chi tiết; một chi tiết qua 2 nhà máy tính ở cả 2, nên 3 nhà máy không cộng thành Toàn khối.

### 11.3. Kỳ và so với kỳ trước (Tổng quan đơn hàng)
- Kỳ: Tháng này, Quý này, Năm nay, Tùy chọn. **Mốc** = ngày cuối kỳ, không quá hôm nay.
- Kỳ trước: cùng khoảng đã trôi qua của tháng / quý / năm trước (đến cùng ngày); kỳ tùy chọn thì là khoảng dài bằng, liền trước.
- Số tại mốc (PO mở, giá trị, trễ, còn phải giao, BBGH chờ, bất cập mở) dựng lại theo ngày nhận PO, ngày giao của BBGH đã duyệt, ngày lập / đóng chứng từ. **Nguy cơ trễ** chỉ có cho hôm nay (không dựng lại được tiến độ quá khứ).
- Giao đúng hạn %: các đợt giao đủ có ngày giao trong kỳ.
- Bảng so sánh chỉ tô tốt / kém ở chỉ số hiệu quả (trễ, nguy cơ, đúng hạn, BBGH chờ, bất cập); số quy mô (số PO, giá trị, số lượng) không tô.

## 12. Kế hoạch & lệnh sản xuất (Mốc 5, migration 0039)

### 12.1. Trạng thái và duyệt
- Luồng: **Nháp → Chờ duyệt → Đã phát hành → Đang sản xuất → Hoàn thành**; nhánh **Dừng** (tiếp tục được) và **Hủy**.
  - "Đang sản xuất" và "Hoàn thành" tự suy từ % quét QR (mục 6); không bấm tay.
  - LSX có trước Mốc 5 coi như đã phát hành. LSX duyệt từ Đề xuất BLĐ là đã phát hành (không duyệt hai lần).
- **Người lập:** quyền `lsx.tao`, chỉ cho nhà máy trong phạm vi của mình (CV KH nhà máy đầu mối; Ban Kế hoạch khối thấy cả 3).
- **Người duyệt:** TP kế hoạch của nhà máy đầu mối (chức danh TP_KH + đúng nhà máy) và có quyền `lsx.duyet`. Không tự duyệt LSX do mình lập hoặc trình. Ngoại lệ: Quản trị viên duyệt thay (mục 12.8).
- **LSX Nháp / Chờ duyệt không quét được tiến độ** (0040, chặn ở máy chủ), trừ khi TP kế hoạch nhà máy đầu mối bật **"Cho phép sản xuất trước"** cho LSX đó (quyền `lsx.duyet`; bật / tắt đều ghi nhật ký; người lập không tự bật). LSX có trước Mốc 5 coi như đã phát hành.
- Từ chối thì trả về Nháp, bắt buộc lý do.

### 12.2. Phân bổ hạng mục PO
- LSX ↔ hạng mục PO là nhiều – nhiều; một LSX chỉ gồm hạng mục của một PO (trừ LSX gom, mục 13).
- ~~Tổng phân bổ không được vượt số lượng hạng mục~~ → **thay bằng 12.11** (0042): được vượt khi có lý do và được duyệt.
- **PO "chỉ đứng pháp nhân":** người lập LSX của nhà máy sản xuất chính (THCK / NMK) thấy số PO, khách hàng, hạng mục (tên, số lượng, hạn giao), **không thấy giá tiền** — hàm `lsx_po_chon` không trả giá, bảng không cấp quyền đọc thẳng.

### 12.3. Kế hoạch, đợt, lịch công đoạn
- Số lượng, ngày bắt đầu, hạn hoàn thành; đợt sản xuất (không bắt buộc) — có chia đợt thì tổng các đợt = số lượng LSX.
- **Lùi lịch:** từ hạn hoàn thành lùi từng công đoạn (từ công đoạn cuối): số ngày = giờ chuẩn × số lượng ÷ (năng lực tuần ÷ 6), tối thiểu 1 ngày; chưa có năng lực thì tính 8 giờ/ngày; cộng ngày chờ chuyển; bỏ Chủ nhật. Sửa tay được.
- **Cân tải:** giờ công = số lượng LSX × giờ chuẩn (theo công đoạn + dòng sản phẩm), rải đều các ngày làm việc của công đoạn; chỉ tính LSX đã phát hành, đang chạy, chưa hoàn thành. > 100% đỏ, 85–100% vàng.

### 12.4. Gantt và đề nghị thay đổi
- Kéo thanh (quyền `lsx.dieu_do`): không đẩy trễ hạn giao PO thì lưu luôn và ghi nhật ký; trễ thì tạo **đề nghị đổi hạn** chờ TP KH duyệt (thanh nét đứt).
- Dừng / tiếp tục / hủy: CV KH đề nghị (lý do bắt buộc) → TP KH duyệt; không tự duyệt.
- LSX **đang dừng hoặc đã hủy** không ghi được tiến độ (chặn khi ghi vào bảng `progress`: quét, xác nhận chuyển giao), báo "LSX … đang dừng, không ghi được tiến độ". Hủy không xóa tiến độ đã có.

### 12.5. Lệnh mẫu → lệnh loạt
- "Chuyển thành lệnh L" (một lần cho mỗi lệnh M): cấp mã mới, `origin_code` = lệnh M, chép chi tiết / công đoạn thành bản riêng; lệnh L bắt đầu ở Nháp, vẫn phải duyệt.

### 12.6. Cảnh báo trễ
- Cùng ngưỡng như PO (`delay_rules`: 7 ngày / 80% / 15 điểm), tính từ % quét thực tế so với lịch bắt đầu – hạn.

### 12.7. Quyền
| Mã | Nội dung | Mặc định |
|---|---|---|
| `lsx.x` | Xem (tên trong đề bài: lsx.xem) | kh, ql, khdh, kt, cn |
| `lsx.tao` | Tạo, sửa nháp, đề nghị dừng / hủy | kh |
| `lsx.duyet` | Duyệt (kèm điều kiện TP KH) | kh, ql |
| `lsx.dieu_do` | Kéo Gantt, sửa lịch | kh |
| `danhmuc.x` / `danhmuc.thoi_gian_chuan` | Xem / sửa thời gian chuẩn, năng lực | kh, ql, kt, cn / kh |

Mã "xem" phải là `<nhóm>.x` vì cơ chế quyền cũ bỏ quyền của nhóm không có mã này.

### 12.8. Quản trị viên duyệt thay (0040, chốt 24/12/2026)
- Tạm thời Quản trị viên có toàn quyền ở mọi phân hệ: duyệt LSX, đề xuất, dừng / hủy / đổi hạn, cho phép sản xuất trước, kiểm tra / duyệt BBGH, **kể cả mục do chính mình lập**; sửa, hủy được BBGH nháp của người khác.
- Mỗi lần Quản trị viên duyệt / từ chối, nhật ký và thanh duyệt ghi **"Duyệt bởi Quản trị viên – <họ tên>"**.
- Công tắc **Thiết lập › "Quản trị viên được duyệt thay"** (mặc định BẬT). Tắt sau khi đã gán TP kế hoạch: quản trị viên chỉ còn duyệt được nếu chính mình mang chức danh đó, và không tự duyệt.
- Kiểm tra ở máy chủ (`qtv_duyet()`).

### 12.9. Phiếu yêu cầu BLĐ: tệp đính kèm
- Tải tệp PDF / JPG / PNG / XLSX / DOCX, tối đa 10 MB, lưu ở bucket riêng tư `dh` (`lsx/<mã>/…`); vẫn giữ ô link.
- Thêm: người có `lsx.tao` trong phạm vi nhà máy, LSX chưa hủy. Xóa: người tải lên khi LSX chưa phát hành, hoặc quản trị viên. Xem: `lsx.x` trong phạm vi nhà máy.

### 12.10. LSX nhiều hạng mục trong cùng một PO (0041, chốt 24/12/2026)
Mục này **thay** phần "số lượng LSX", "hạn", "đợt", "cân tải" và "%" ở 12.3, 12.5, 12.6 đối với LSX nối hạng mục PO. LSX nguồn phiếu / chỉ đạo BLĐ giữ như cũ.
- **Không còn số lượng chung:** mỗi hạng mục là một dòng có SL phân bổ, hạn hoàn thành (mặc định = hạn giao PO, sửa được) và BOM riêng. Danh sách LSX hiện "n hạng mục" khi nhiều hơn một; **không cộng SL các hạng mục khác nhau**.
- **Hạn LSX = hạn sớm nhất** của các hạng mục (máy chủ tự tính).
- **BOM:** chi tiết gắn hạng mục (`items.po_line_id`); SL cần = SL hạng mục × định mức. **Mục** trên nhãn QR không trùng giữa các hạng mục (ví dụ 1.1, 2.1). Cách quét không đổi. LSX chỉ có một hạng mục thì chi tiết tự gắn vào hạng mục đó.
- **Tiến độ hạng mục:** bình quân % công đoạn theo giờ công chuẩn; có công đoạn chưa khai giờ chuẩn (khai 0 giờ cũng là đã khai) thì tính theo số chi tiết. **% LSX:** bình quân trọng số giờ công (SL hạng mục × giờ chuẩn); có hạng mục chưa tính được giờ thì trọng số theo số chi tiết. Còn chi tiết hay hạng mục chưa xong thì không lên 100%.
- LSX nhiều hạng mục mà còn chi tiết **chưa gắn hạng mục** (dữ liệu cũ): mọi hạng mục lấy % chung của LSX.
- **Cảnh báo trễ** tính theo từng hạng mục; LSX hiện "Trễ x/n hạng mục".
- **Đợt sản xuất** ghi SL theo từng hạng mục; tổng các đợt của mỗi hạng mục = SL hạng mục; hạn đợt không vượt hạn của hạng mục có trong đợt.
- **Lịch công đoạn** riêng cho từng hạng mục, lùi từ hạn của hạng mục; hạng mục đã có BOM thì theo công đoạn của BOM. **Gantt:** LSX → hạng mục → công đoạn; kéo quá hạn giao PO của hạng mục thì thành đề nghị đổi hạn.
- **Cân tải:** giờ công = SL hạng mục × giờ chuẩn, theo lịch của hạng mục.
- **M → L:** nhập SL theo từng hạng mục; BOM chép theo hạng mục được chọn.
- **Form Tạo LSX:** cảnh báo (không chặn) khi hạn giao các hạng mục chọn cách nhau quá 30 ngày (ngưỡng chỉnh ở Thiết lập) hoặc có hạng mục đã quá hạn giao. Tên đơn hàng tự điền theo hạng mục, sửa được.

### 12.11. Lập LSX vượt số lượng đơn hàng (0042, chốt 24/12/2026)
- Bảng chọn hạng mục (Tạo LSX, Sửa kế hoạch): **SL ĐH · Đã lập LSX · Lập LSX này** (mặc định = còn lại) **· Còn lại** = SL ĐH − Đã lập − Lập LSX này (âm thì tô đỏ). Hạng mục đã lập đủ vẫn chọn được. Bấm số "Đã lập LSX" thấy từng lệnh và SL.
- **Chỉ lệnh L trừ** vào SL đơn hàng; lệnh M và F hiện riêng "Mẫu: x · Làm lại: y". LSX đã hủy trả lại SL; LSX đang dừng vẫn tính.
- Tổng LSX L **được vượt** SL ĐH: cảnh báo, **bắt buộc lý do** (Bù hao hụt / phế phẩm · Làm dư dự phòng · Khách tăng SL chờ PO bổ sung · Khác) **và ghi chú**; chỉ phát hành khi TP kế hoạch duyệt (hoặc quản trị viên theo công tắc duyệt thay). Máy chủ chặn trình và phát hành khi thiếu lý do.
- Phần vượt của mỗi hạng mục thuộc về **lệnh nhận số lượng sau cùng** (cờ "Vượt SL ĐH +n"); hàng đợi duyệt tô nổi và hiện lý do.
- LSX **đã phát hành**: số lượng chỉ được tăng (giảm phải qua Dừng / hủy). Tăng làm vượt thì **về Chờ duyệt** (trong lúc chờ xưởng không quét được, trừ khi cho phép sản xuất trước). Không duyệt thì trở về số lượng cũ và LSX chạy tiếp. Trang PO không tăng vượt được LSX đã phát hành.
- **BBGH giao khách** vẫn không được vượt số lượng PO.

**Nhiều người cùng làm (0043):** mọi thao tác đổi số lượng hoặc trạng thái duyệt của LSX khóa các dòng hạng mục PO liên quan (theo thứ tự id) trước khi tính "đã lập", nên hai người cùng lập cho một hạng mục không thể cùng lọt qua kiểm tra vượt SL.

## 13. LSX gom nhiều PO, dự báo sản lượng, chuyến cont (Mốc 5C, migration 0045–0048)

### 13.1. Sản phẩm
- **Một mã sản phẩm = một mẫu = một BOM.** Mã trên hạng mục PO (không phân biệt hoa thường, bỏ khoảng trắng đầu cuối) trùng mã trong Danh mục sản phẩm thì mới gom được.
- Quy cách đóng kiện: bộ/kiện, kiện/cont 20ft, kiện/cont 40ft.
- **Dòng sản phẩm bắt buộc**, chỉ chọn trong 12 dòng (mục 2.2). Phần mềm không tạo mã dòng mới từ tên sản phẩm. Sản phẩm đã có LSX thì không đổi sang dòng khác.
- **LSX chỉ chứa hạng mục / sản phẩm cùng dòng** (máy chủ chặn mọi đường ghi). Hạng mục PO có mã chưa khai trong danh mục thì chưa rõ dòng nên chọn được ở mọi dòng.
- Form lập LSX theo thứ tự **Nhà máy đầu mối → Dòng sản phẩm → Khách hàng · Sản phẩm** (lọc theo dòng); chọn sản phẩm trước thì tự điền dòng.
- **Bảng chọn PO / hạng mục** dùng chung ở mọi form lập và sửa LSX: Chọn | PO / Hạng mục | SL đơn hàng | Đã lập LSX (bấm xem LSX trước) | Lập LSX này | Còn lại (= SL ĐH − Đã lập − Lập LSX này; âm thì đỏ “vượt n”). Cuối bảng có dòng tổng **theo từng đơn vị tính** (ngoại lệ duy nhất được cộng nhiều dòng PO); lệnh gom / theo dự báo ghi thêm Phân bổ cho PO / Chưa phân bổ.

### 13.2. Dự báo / Hợp đồng khung
- Một dự báo cho mỗi **khách × nhà máy đầu mối**; mỗi lần lưu là một **phiên bản** đầy đủ (sản phẩm × tháng), ghi ai, khi nào, lý do (bắt buộc từ v2). Số hợp đồng khung không bắt buộc; giá tham khảo chỉ người có quyền `po.gia` thấy.
- PO thuộc tháng theo **hạn giao** của hạng mục. Tuần thuộc tháng của ngày **Thứ Năm**; sản lượng dự báo tuần = làm tròn lên (dự báo tháng ÷ số tuần của tháng).
- Cảnh báo: PO tháng **vượt** dự báo; PO **dưới 70%** dự báo khi tháng còn 7 ngày (hai ngưỡng chỉnh ở Thiết lập).

### 13.3. LSX gom
- Một LSX gom nhiều dòng PO nếu **cùng khách hàng, cùng mã sản phẩm, cùng nhà máy đầu mối**; máy chủ kiểm tra. PO "chỉ đứng pháp nhân" không gom. LSX thường giữ quy tắc "một PO".
- Khuyến nghị **1 LSX = 1 sản phẩm × 1 tuần**. Lệnh có **một số lượng chung và một BOM**; phân bổ cho dòng PO chỉ để chia thành phẩm. Số chưa phân bổ: "Chưa phân bổ" (lệnh theo dự báo) hoặc "Tồn thành phẩm chờ PO".
- Hai nguồn: **Gom PO theo kỳ** (gợi ý PO có hạn giao trong 7 ngày sau tuần sản xuất + 2 ngày đóng kiện) và **Theo dự báo**. Cả hai đều phải duyệt như LSX thường. Gom PO mà số lượng lớn hơn tổng PO chọn thì bắt buộc lý do.
- Cảnh báo, không chặn: hạn giao các PO cách nhau quá 14 ngày; số lượng vượt sản lượng 2 tuần theo dự báo; **tuần sản xuất bắt đầu sau hạn giao sớm nhất trong lệnh** (lệnh thường: ngày bắt đầu sau hạn giao sớm nhất). Hai cảnh báo hạn giao do máy chủ tính (`lsx_canh_bao`) và hiện ở trang LSX.
- Nhập “Lập LSX này” quá số còn lại của một dòng PO: phần vượt không phân bổ cho PO (thành làm dư / chưa phân bổ).
- Đầu trang LSX gom ghi riêng “Tuần sản xuất” và “Hạn giao PO sớm nhất · muộn nhất”.
- Hạn LSX = hạn giao sớm nhất; chưa có PO thì Chủ nhật của tuần. Đợt sản xuất: mỗi hạn giao một đợt, ghi phục vụ PO nào.

- Form lập lệnh gom: đổi nhà máy, dòng sản phẩm hoặc khách hàng · sản phẩm thì xóa hết bảng PO, ô chọn, số lượng, tên LSX, gợi ý lệnh còn dư rồi tải lại. Tên trên dòng PO lấy từ hạng mục PO, thiếu thì lấy tên trong danh mục Sản phẩm.
- Dòng sản phẩm không có sản phẩm nào có PO / dự báo: báo rõ và gợi ý các dòng đang có.
- Mọi form lập LSX cần duyệt (kể cả "Chuyển thành lệnh L") có hai nút **Lưu nháp** và **Tạo và trình duyệt** (chuyển thẳng sang Chờ duyệt). Quản trị viên có thêm **Tạo và duyệt luôn** khi công tắc duyệt thay (12.8) đang bật. Lập và trình / duyệt trong cùng một giao dịch: một bước lỗi thì không sinh lệnh, không mất số. Đề xuất BLĐ không có bản nháp: "Gửi đề xuất".

### 13.4. Mốc khóa kế hoạch
| Vùng | Tuần | Sửa LSX đã phát hành |
|---|---|---|
| Đóng băng | tuần hiện tại (và tuần đã qua) | đổi số lượng / ngày phải **đề nghị**, TP kế hoạch duyệt |
| Chắc chắn | 2 tuần kế tiếp | CV kế hoạch sửa được, ghi nhật ký; không giảm dưới số đã phân bổ; tăng vượt số đã phân bổ phải đề nghị |
| Dự kiến | từ tuần thứ 4 | như Chắc chắn; LSX nháp theo dự báo tự cập nhật |
- Số tuần mỗi vùng chỉnh ở Thiết lập.
- **Dự báo đổi:** tăng thì tăng các LSX của tuần chưa đóng băng, giảm thì chỉ giảm LSX theo dự báo. LSX nháp theo dự báo ở vùng Dự kiến sửa trực tiếp; lệnh khác tạo **đề nghị đổi kế hoạch** chờ duyệt. Vùng Đóng băng không đụng. Không tự sửa LSX đã duyệt.

### 13.5. Phân bổ thành phẩm cho PO
- Thành phẩm chia theo **hạn giao** sớm trước; cùng ngày thì PO nhận trước. Trạng thái dòng PO: Chưa có hàng / Đủ một phần (thiếu n) / Đủ hàng / Đã giao.
- PO mới (cùng khách, sản phẩm, nhà máy) tự gắn vào phần chưa phân bổ của LSX, tuần sớm trước. Sửa PO giữ phân bổ cũ; hủy PO trả lại phần đã phân bổ. Hết phần dư thì lập LSX tuần kế tiếp.
- LSX báo "Trễ x/n PO". Khi có phân hệ Kho, phần dư chuyển thành tồn kho thành phẩm.

### 13.6. Chuyến cont
- Một chuyến: một khách, một nhà máy, cont 20ft hoặc 40ft, ngày đóng cont, ETD, các dòng PO kèm số lượng (không vượt phần còn phải giao).
- Lấp đầy = tổng (số kiện làm tròn lên ÷ kiện/cont của mẫu). Chưa làm: giới hạn theo khối lượng / thể tích.
- Trạng thái: Dự kiến → (Đủ hàng: tự tính) → Đã đóng cont → Đã xuất. Cảnh báo chuyến chưa đầy, PO chưa đủ hàng khi còn 2 ngày đến ngày đóng cont, giai đoạn Đóng kiện của LSX xếp lịch không kịp ngày đóng cont.
- **Lập BBGH**: mỗi PO một biên bản **nháp**, cùng số chuyến; quy tắc duyệt BBGH và chặn giao vượt số lượng PO giữ nguyên. Packing list in gộp cả chuyến.

## 14. Kế hoạch sản xuất theo giai đoạn (Mốc 5B)

### 14.1. 13 giai đoạn

- **Chuẩn bị** (nối tiếp bắt buộc): 1 Hồ sơ kỹ thuật SX · 2 Kiểm tra vật tư · 3 Nesting · 4 Giao việc máy.
- **Sản xuất:** 5 Tạo phôi · 6 Định hình · 7 Gia công cắt gọt · 8 Hàn · 9 Xử lý bề mặt · 10 Vật tư mua ngoài · 11 Lắp ráp · 12 Đóng kiện · 13 Giao hàng.

### 14.2. Danh mục công đoạn BOM (0052)

- Mỗi cột công đoạn **AY–FX** của sheet ĐMVT(CHÍNH) là một công đoạn BOM: nhà máy, xưởng/tổ, tên, giai đoạn, loại (Trong nhà máy / Gia công ngoài / Mua ngoài / Kho / Ngoài phạm vi). Trùng tên ở xưởng khác là công đoạn khác.
- SMRM và Xưởng TBDD thuộc nhà máy THCK. EO "Lắp đặt" là **sau giao**: hiện riêng, không tính hạn giao.
- **Tách hai khái niệm (0053):** "Cột BOM" (130 cột: khối lượng, giai đoạn, lập kế hoạch) và "Điểm quét" (nơi xưởng thật sự quét: tổ / máy / khu vực, bảng `stages`). Ánh xạ **nhiều-một** Cột BOM → Điểm quét, sửa được, có nhật ký; mọi chỗ tạo bước quét khi import BOM đọc bảng này. Cách quét không đổi.
- **Ánh xạ ban đầu** theo 23 công đoạn quét của hệ thống cũ. Điểm chung (một điểm nhiều cột) phải được duyệt trước khi lưu.
- **Quy tắc đã duyệt (0054):**
  - Mỗi cột BOM loại "Trong nhà máy" và "Gia công ngoài" là **một điểm quét riêng**, tên "Công đoạn – Xưởng/Nhà máy", không trùng. Cột đã nối giữ điểm hiện có. Danh sách tên mới phải được duyệt trước khi tạo.
  - Cột kho giữ điểm quét kho. Mua ngoài, khách cấp, NM khác: không tạo điểm quét sản xuất (ghi nhận khi nhận hàng). Ngoài phạm vi: không tạo.
  - **Ngừng sử dụng:** EW, EX (xưởng sơn TBDD đã hủy): không xóa, không điểm quét, không giai đoạn; BOM đánh dấu 2 cột này thì báo lỗi cho Kỹ thuật. Bật lại được.
  - **7 điểm quét cũ gộp** (Hàn THCK, Sơn THCK, Hàn Dân dụng, Lắp ráp Dân dụng, Cắt Plasma TBCD, Gia công SMRM, Khung thân vỏ KTV): LSX cũ quét tiếp; không dùng cho BOM mới; có giai đoạn để báo cáo cộng được.
  - **Người quét** gán theo điểm quét (Nền tảng → Gán người quét, quản trị viên), dùng cơ chế quyền quét công đoạn cũ. LSX có chi tiết đi qua điểm chưa có người quét thì cảnh báo.
- **Cột chưa có điểm quét:** không tạo hàng loạt; import BOM báo "Chưa có điểm quét" để người có quyền tạo mới hoặc gán vào điểm có sẵn ngay trên màn import.
- **Hai cột về cùng một điểm quét:** tạo 2 lượt (visit 1, 2) đúng thứ tự trong BOM.
- **Tiến độ giai đoạn:** lấy từ điểm quét, phân về cột BOM / giai đoạn theo ánh xạ; điểm quét gom nhiều giai đoạn thì ghi rõ trong báo cáo.
- Sửa ở Nền tảng → Danh mục → Công đoạn BOM (quyền `danhmuc.cong_doan_bom`); mọi tính toán đọc bảng này.

### Import BOM (0055)

- Import ở trang chi tiết LSX (nút "Import BOM"), quyền `bom.import`; một file dùng được cho nhiều LSX cùng PO. Không import cho lệnh F (lấy chi tiết từ LSX gốc) và lệnh đã hủy.
- LSX nhiều hạng mục: mỗi hạng mục một BOM, Mục tự thêm số hạng mục ("2.1.3"). LSX gom: một BOM cho cả lệnh.
- **SL chi tiết = SL lệnh (hoặc hạng mục) × SL/bộ.** SL/ĐH trong file khác thì cảnh báo, không dùng. Khối lượng quy đổi theo cùng tỷ lệ. SL/bộ trống tính là 1.
- Công đoạn quét theo danh mục "Công đoạn BOM". Ô nhiều số ("2,4") là nhiều lượt; ô chỉ có "x" lấy thứ tự theo cột (lẫn với ô có số thì xếp sau, có cảnh báo).
- Cột mua ngoài / ngoài phạm vi không tạo công đoạn. Dòng chỉ mua ngoài hoặc khách cấp không tạo chi tiết quét (vẫn lưu trong phiên bản BOM).
- **Lỗi nặng, không ghi:** thiếu Mục, thiếu mã, thiếu hoặc sai SL, trùng Mục, trùng mã trong cùng cụm, không có công đoạn nào, cột chưa có trong danh mục, cột ngừng sử dụng, cột chưa có điểm quét (tạo hoặc nối ngay trên màn hình nếu có quyền `danhmuc.cong_doan_bom`).
- **Phiên bản v1, v2…** lưu người import, thời điểm, thay đổi (thêm / bớt / đổi SL / đổi công đoạn). Ghép chi tiết theo Mục + mã, rồi theo mã.
- **Không làm mất số đã quét:** không được bỏ công đoạn (lượt) đã quét hoặc giảm SL dưới số đã làm của chi tiết được giữ. Chi tiết bị bỏ thì hủy (không xóa), lịch sử quét còn.
- **Cân đối vật tư:** theo vật liệu + quy cách của chi tiết không có chi tiết con; tồn kho (kg) và ngày dự kiến về nhập tay đến khi có phân hệ Kho.

## Tổng quan sản xuất 3 tầng (chốt 31/12/2026, 0057)

- **Tầng tổng quan** (Tiến độ SX › Tổng quan sản xuất): đơn vị chính là **LSX**.
  - Đang chạy: đã phát hành hoặc được sản xuất trước, chưa hoàn thành, không dừng.
  - Trễ / nguy cơ trễ: cùng công thức với màn hình Lệnh sản xuất (`lsx_gon`). Sắp giao: hạn trong 7 / 14 ngày tới. Đang dừng đếm riêng.
  - Theo nhà máy: LSX được tính ở mọi nhà máy có công đoạn (hoặc chủ trì); Toàn khối đếm mỗi LSX một lần.
  - % tiến độ: theo khối lượng (`items.kl_dh`); có LSX thiếu kg thì theo giờ công chuẩn; thiếu cả giờ chuẩn thì theo lượt công đoạn (SL × số công đoạn). Thẻ ghi rõ đang tính theo cách nào. Một nhà máy chỉ tính công đoạn của nhà máy đó.
  - “LSX đang ở giai đoạn nào”: mỗi LSX đang chạy đứng ở giai đoạn sản xuất sớm nhất còn việc chưa xong.
- **Tầng công đoạn**: chờ làm (công đoạn trước đã xong, trừ phần đang chờ nhận) và chờ nhận, tính bằng kg và lượt. Số tuần tồn = giờ công chuẩn ÷ năng lực giờ / tuần; trên 1 tuần là nghẽn (đỏ), từ 0,7 tuần là sắp nghẽn (vàng). Lệnh đang dừng không tính.
- **Tầng LSX** (chi tiết LSX › Tiến độ), “Chi tiết cản tiến độ”, chỉ nêu ngoại lệ:
  - Trễ hạn: công đoạn đầu tiên quá hạn mà chưa đủ số (hạn công đoạn, không có thì hạn giao).
  - Thiếu đồng bộ: cụm có bước Hàn / Lắp ráp chưa xong, còn chi tiết con (`parent_id`) chưa xong, và đã có con xong đang chờ, hoặc cụm đã làm dở, hoặc đã tới ngày bắt đầu / quá hạn.
  - Chờ nhận quá X ngày (Thiết lập, mặc định 2).
  - Đang có lệnh F làm lại.
  - “Chưa có phiếu giao việc”: bật khi có giai đoạn Giao việc máy.

## In nhãn QR chi tiết (0059, 0060)

- LSX **Nháp** hoặc **Chờ duyệt** (kể cả chờ duyệt lại vì tăng SL) không in được nhãn, trừ khi đã “Cho phép sản xuất trước”. Đây là cùng điều kiện đang chặn quét tiến độ; máy chủ kiểm.
- Cột PO ở trang Tiến độ SX: LSX gom ghi “Gom n PO” (xem được danh sách), lệnh theo dự báo ghi “Theo dự báo”.

### Kế hoạch sơ bộ (0061)

- Số ngày theo mẫu của dòng sản phẩm (không có thì mẫu mặc định): chuẩn bị 4 / 1 / 2 / 1 ngày; sản xuất khởi điểm Tạo phôi 2, Định hình 1, Cắt gọt 2, Hàn 2, Bề mặt 2, Mua ngoài 15, Lắp ráp 2, Đóng kiện 1, Giao hàng 1. Hoặc chép thời gian thực tế của LSX đã hoàn thành cùng dòng.
- Lùi lịch từ hạn giao, dự phòng 2 ngày, gối đầu 30% giữa các giai đoạn sản xuất (tính trên giai đoạn ngắn hơn trong hai bước liền nhau, làm tròn xuống); chuẩn bị nối cứng; Định hình và Cắt gọt song song; mua ngoài về trước Lắp ráp và chỉ đặt sau khi kiểm tra vật tư. Bỏ Chủ nhật và ngày nghỉ.
- Hạn: lệnh F theo ngày LSX gốc cần; lệnh khác lấy sớm nhất trong hạn PO chưa giao đủ và ngày đóng cont; không có thì hạn của LSX. Người lập sửa được. Không tự dời hạn.
- Lệnh F chỉ có các giai đoạn của bước làm lại, gắn ưu tiên cao. Giai đoạn “Không cần” phải ghi lý do. LSX đã hoàn thành / hủy không lập thêm.
- “Cùng tải” mới là số LSX cùng chạy giai đoạn trong khoảng ngày, chưa so với năng lực (làm ở kế hoạch chi tiết).

### Xếp kế hoạch sơ bộ theo tiến độ (0062)

- Giai đoạn đã có số quét: lấy ngày bắt đầu (và kết thúc nếu đủ số) thực tế, không xếp lại. Đang làm: ngày xong dự kiến = hôm nay + phần ngày còn lại theo % đã quét (ít nhất 1 ngày).
- Đã có sản xuất chạy thì 4 giai đoạn chuẩn bị là “Đã qua” (ngày nhập tay được, không sau hôm nay).
- Phần còn lại xếp từ hôm nay. “Sớm nhất” (mặc định): làm ngay khi giai đoạn trước cho phép. “Muộn nhất”: lùi từ hạn giao, không còn dự phòng. Lưu cách xếp theo LSX.
- Dự phòng = số ngày làm việc từ ngày xong dự kiến đến hạn giao (dư) hoặc vượt hạn (thiếu).
- Ngày của phần chưa làm được tính lại theo hôm nay mỗi lần mở, kể cả kế hoạch đã lưu (lưu giữ số ngày, cách xếp, hạn giao).

### Lịch làm việc (0063)

- Mặc định làm Thứ Hai – Thứ Bảy. Ngày riêng của nhà máy được ưu tiên hơn lịch dùng chung; có ngày nghỉ và ngày làm bù / làm Chủ nhật.
- Điền sẵn lễ 2026–2027: 01/01, Giỗ Tổ, 30/04, 01/05, Quốc khánh 02/09 và một ngày liền kề, 24/11; từ 2027 thêm 27/07. Nghỉ bù chỉ khi lễ trùng Chủ nhật. Tết Âm lịch do công ty nhập.
- Dùng cho kế hoạch sơ bộ, lịch công đoạn, cân tải và cảnh báo “Nguy cơ trễ” (số ngày còn lại và tỷ lệ thời gian đã qua đều tính theo ngày làm việc; “Trễ hạn” vẫn là quá ngày hạn).
- Giai đoạn đang làm: còn lại = khối lượng còn lại ÷ tốc độ (kg, không đủ kg thì lượt, chia số ngày làm việc từ lần quét đầu tính cả hôm nay). Mới có 1 ngày thì lấy số ngày mẫu × phần còn lại. Tối thiểu 1 ngày.
- Giai đoạn không áp dụng được ẩn (LSX có BOM: giai đoạn 5–11 không có chi tiết; lệnh F: ngoài các bước làm lại); Hồ sơ → Giao việc máy, Đóng kiện, Giao hàng của lệnh thường không ẩn. Có nút “Hiện tất cả giai đoạn”.

### Đề xuất kế hoạch từ BOM (0064)

- Cần LSX có chi tiết (import BOM hoặc chi tiết đang có). Chuẩn bị theo mẫu dòng sản phẩm; giai đoạn đã có tiến độ giữ thực tế.
- Số ngày = lớn hơn giữa tối thiểu và khối lượng ÷ năng suất (chỉnh theo nhà máy ở Mẫu kế hoạch giai đoạn). Hàn theo mét đường hàn khi mọi chi tiết hàn đều có số, thiếu thì theo cụm; Bề mặt theo m² (sơn, không có thì ED), thiếu thì theo lượt; mạ kẽm nhúng nóng +7 ngày; Lắp ráp, Đóng kiện theo số sản phẩm; Mua ngoài 15 ngày.
- Cột đường hàn và diện tích trong BOM hiểu là tổng của cả dòng (theo SL/ĐH), quy đổi theo số lượng của lệnh. Năng suất mặc định theo mét (200 m/ngày) và m² (400 m²/ngày) là số tạm, cần xưởng xác nhận.
- Tải: chỉ cộng các LSX đã lưu kế hoạch. Còn chỗ trước hạn thì dời giai đoạn để không vượt 100%, hết chỗ thì cảnh báo. Không tự dời hạn giao.
- Vật tư thiếu có ngày về: Nesting xong sau ngày về, Tạo phôi bắt đầu sau đó.
- Ngày sửa tay được giữ khi tính lại; “Tính lại theo đề xuất” bỏ hết sửa tay. Lưu đề xuất giữ bản sơ bộ để so sánh; trạng thái “Đề xuất chờ xác nhận”.

### Bổ sung đề xuất kế hoạch (0065)

- Trong file BOM: đường hàn (GB) là m/CT, diện tích sơn (FZ) là m²/CT, phần mềm nhân số lượng; ED / phốt phát / xi mạ (GA) là m²/ĐH, chia SL/ĐH.
- Năng suất 200 m hàn/ngày và 400 m²/ngày là số tạm, hiện nhãn cho tới khi có người lưu.
- Tải xưởng cộng mọi LSX đã phát hành hoặc cho sản xuất trước; LSX chưa lưu kế hoạch đề xuất dùng bản tính tự động (ghi “chưa lưu”).
- Bước Kho là mốc, không thuộc giai đoạn.

### Duyệt kế hoạch (0066)

- CV lập và gửi → TBP kế hoạch kiểm tra → TP kế hoạch duyệt, cùng nhà máy đầu mối; áp dụng cho sơ bộ và chi tiết. Không tự xử lý kế hoạch mình gửi. Công tắc “Quản trị viên được duyệt thay” áp dụng cho cả hai bước.
- Trả về ở bước nào cũng bắt buộc ghi lý do. Đang chờ thì không sửa được.
- Duyệt kế hoạch chi tiết lần đầu = kế hoạch gốc (bản chụp, không sửa). Điều chỉnh sau đó ghi lý do, đi lại đủ 3 bước; mỗi lần duyệt lưu thêm một bản, cột “KH gốc” luôn là bản đầu tiên. Đã có kế hoạch gốc thì không quay về sơ bộ.
- Trạng thái: Chưa có KH → Sơ bộ → Đề xuất chờ xác nhận → Chờ kiểm tra → Chờ duyệt → Đã duyệt → Điều chỉnh (sơ bộ được duyệt ghi “Sơ bộ đã duyệt”).

### Sửa và giao diện kế hoạch (0067, 0068)

- Diện tích sơn (FZ) và ED / xi mạ (GA) trong BOM là m²/ĐH (đã nhân SL/ĐH): chia SL/ĐH ra m²/CT. Đường hàn (GB) là m/CT.
- Đóng kiện: số kiện = SL ÷ bộ/kiện của danh mục Sản phẩm, năng suất theo kiện/ngày (20 kiện/ngày là số tạm); thiếu quy cách ở bất kỳ dòng nào thì tính theo sản phẩm.
- Người gửi rút lại được kế hoạch khi còn chờ kiểm tra.
- Trang Kế hoạch sản xuất: ✓ xong, % theo số quét, ngày bắt đầu kế hoạch nếu chưa làm, ô đỏ khi quá ngày của kế hoạch đã lưu. Trễ = lịch hiện tại vượt hạn giao hoặc hạn đã trễ; Nguy cơ = hết dự phòng.

### Tốc độ thực tế, cảnh báo và tính sẵn (0069)

- Chỉ lấy tốc độ thực tế để dự kiến ngày xong khi giai đoạn đã quét ít nhất 2 ngày khác nhau và đạt từ 10%; chưa đủ thì theo số ngày kế hoạch × phần còn lại.
- Giai đoạn kéo quá 60 ngày làm việc: cảnh báo “Kiểm tra năng suất / đơn vị”.
- “Nút thắt tuần tới” chỉ hiện khi tải từ 85% năng lực.
- Trang Kế hoạch sản xuất, Gantt, Cân tải đọc kết quả tính sẵn (máy chủ tính mỗi 5 phút, trang tính bù ở nền); số có thể là của lần tính trước cho tới khi tính xong.
