# Quy tắc nghiệp vụ — Phần mềm kế hoạch & tiến độ sản xuất khối 3 nhà máy

> Đây là nguồn quy tắc duy nhất. **Đọc file này trước khi làm bất cứ phần nghiệp vụ nào.**
> Khi quy tắc thay đổi, sửa ở đây trước rồi mới sửa code. Ghi ngày cho mỗi lần đổi.
> Cập nhật: 23/12/2026.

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
    - "TP KH" = tài khoản có chức danh duyệt IO là TP kế hoạch **và** thuộc đúng nhà máy đầu mối. Quản trị viên không được miễn.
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
- **IO sửa lỗi:** theo mục 4.1.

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

## 6a. Quét QR, chuyển giao, hoàn tác (Mốc 2, migration 0029)

Dùng lại bảng và hàm của hệ thống cũ (`progress`, `handover`, `save_scans`, `confirm_handovers`, `undo_scan`…); 0029 chỉ thêm các chặn dưới đây.

- **Quét ở công đoạn nào thì ghi số làm xong ở công đoạn đó.** Công đoạn phải có trong trình tự của chi tiết (`items.steps`).
- **Không vượt SL/ĐH** (như hệ thống cũ). Hai người quét cùng lúc không cộng sai: máy chủ khóa theo (chi tiết, công đoạn, lần) rồi mới cộng.
- **Không nhảy cóc** (mới, hệ thống cũ KHÔNG chặn): số đã làm ở một công đoạn không được vượt số đã làm ở công đoạn liền trước.
  Hai ngoại lệ giữ lại từ hệ thống cũ:
  - **Tự xong theo công đoạn sau:** nếu công đoạn sau đã ghi nhiều hơn (dữ liệu cũ, hoặc quét bổ sung), công đoạn trước được ghi tới mức đó.
  - **Cụm cha:** chi tiết con được coi là xong tới mức cụm lắp ráp cha đã làm.
  - Ghi bước trước và bước sau **trong cùng một lần lưu** thì được tính cùng nhau.
- **Bước nhận hàng từ nơi khác không quét thẳng**, phải nhận ở **Chuyển giao › Chờ nhận** (ghi bên giao, bên nhận, số lượng, thời gian):
  - **Chuyển nhà máy** (`NHA_MAY`): hai nhà máy nội bộ khác nhau, ví dụ Chấn THCK → Kho TBCD (cặp Kho → Kho). BBGH và ký điện tử để Mốc 4.
  - **Bước bên ngoài** (`BEN_NGOAI`): đi / về nhà máy bên ngoài (mạ kẽm, KTV…).
  - **THCK ↔ Xưởng Dân dụng** (`XUONG`): ghi giao nhận như trên nhưng **không tính là chuyển nhà máy** (cùng THCK).
  - Cùng xưởng (`CUNG`): quét thẳng hoặc nhận ở Chuyển giao đều được.
- **Nhãn QR cũ quét được:** nhãn ghi mã LSX cũ (`items.lsx_old`) được đổi sang mã mới (`scan_code_new`) khi khớp đúng một chi tiết theo LSX cũ + mục + mã chi tiết.
- **Hoàn tác** (giữ nguyên hệ thống cũ, quyền `scan.d`): chỉ dòng của chính mình, trong **10 phút**, khi công đoạn sau chưa nhận / chưa xử lý, chưa có BBGH hay phiếu QC.
  0029 thêm: không hoàn tác nếu làm công đoạn trước ít hơn công đoạn sau (hoàn tác ở công đoạn sau trước).
- **Trả lại** hàng cho công đoạn trước: bắt buộc ghi lý do; số trả lại bị trừ khỏi công đoạn trước (hệ thống cũ).
- **Hạn chế cũ còn giữ:** chi tiết có dữ liệu từ trước khi có chuyển giao (không có dòng "chờ nhận") thì bước nhận hàng từ nhà máy khác chưa nhận được; sẽ xử lý khi chuyển dữ liệu cũ (Mốc 8).
- **Tổng quan / báo cáo:** một chi tiết tính ở từng nhà máy mà nó đi qua; "trễ hạn" = chưa xong mà quá hạn công đoạn (hoặc hạn giao nếu không có hạn công đoạn).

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
| Khối "TCT Thiết bị Cơ khí Dân dụng" là mã công đoạn riêng `THCK.DD_*` trong `process-stages.ts` | Vẫn thuộc THCK, đặt là **Xưởng Dân dụng** (`DD`), dùng công đoạn trong danh mục chung; chuyển với THCK không lập IO (mục 1, chốt 22/12/2026) |
