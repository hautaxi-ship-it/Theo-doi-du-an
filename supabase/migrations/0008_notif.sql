-- =====================================================================
-- 0008_notif · nguồn: sql/supabase_patch_notif.sql (sinh bởi tao_migrations.py — sửa file nguồn rồi chạy lại, KHÔNG sửa tay)
-- Đã có version 0008 trong public.app_migrations -> bỏ qua (NOTICE). Chưa có -> chạy rồi ghi lại.
-- =====================================================================
do $mig$
declare v text := '0008'; nm text := 'notif'; old text;
  b text := $m0008$
-- =====================================================================
-- CHUÔNG THÔNG BÁO (V13) · Baocaotiendo SG · 11/12/2026
-- Chạy SAU supabase_patch_esign.sql (V12). Một giao dịch, chạy lại nhiều lần an toàn. KHÔNG thêm bảng, KHÔNG đổi dữ liệu.
--
-- Cơ chế "CHỈ ĐẾM VIỆC CẦN LÀM": máy chủ KHÔNG lưu từng thông báo. Một RPC đọc notif_summary() đếm lúc gọi:
--   esign  es_turn   hồ sơ chờ tôi ký (đã đến lượt)                       → #/esign (1 hồ sơ: #/esign/hs-<id>)
--          es_done   hồ sơ tôi tạo đã hoàn tất trong 7 ngày (fyi)          → #/esign/toi-tao
--          es_refuse hồ sơ tôi tạo bị từ chối trong 7 ngày                 → #/esign/toi-tao
--   ho     ho_in     dòng chuyển giao chờ xác nhận ở công đoạn của tôi    → #/scan/cho-xac-nhan   (giống ho_counts().in)
--          ho_ret    dòng bị trả lại chưa xem                             → #/scan/bi-tra-lai     (ho_counts().ret)
--          ho_rcv    dòng đã nhận chưa báo tiến độ                        → #/scan/da-nhan        (ho_counts().rcv)
--   sys    lsx_late  LSX có bước quá hạn chưa xong ở công đoạn của tôi    → #/ovw/tre-han
--          lsx_stale LSX đã xong > 7 ngày chưa chuyển Lịch sử            → #/his (giao diện mở danh sách nhắc)
-- Mỗi mục: {key, cat, title, detail, count, at (thời điểm mới nhất), link, fyi?, more?}
--   (ho_in / ho_rcv đếm tối đa 100: more = true nghĩa là "hơn 99"); chỉ trả mục có count > 0.
-- Phạm vi: quản trị = mọi công đoạn; nhân viên = my_stages(); Quản lý (chỉ xem) = mọi công đoạn nhưng KHÔNG có mục chuyển giao
-- (không xác nhận được); E-Sign chỉ khi có tab "Ký E-Sign" (esign_tab). Mục "có bản cập nhật app" do giao diện tự thêm (service worker).
-- =====================================================================

do $$ begin
  if to_regclass('public.esign_req') is null or to_regprocedure('public.esign_tab(uuid)') is null then
    raise exception 'Chưa chạy supabase_patch_esign.sql (V12). Chạy bản vá đó trước rồi chạy lại file này.';
  end if;
end $$;

-- Hồ sơ trình ký chờ ký: tra nhanh theo hồ sơ (đếm người còn chờ có thứ tự nhỏ nhất)
create index if not exists esign_signer_wait on public.esign_signer (req_id, ord) where status = 'cho';
-- Hồ sơ tôi tạo đã kết thúc gần đây
create index if not exists esign_req_done on public.esign_req (created_by, done_at) where status in ('hoan_tat', 'tu_choi');

create or replace function public.notif_vn_day(d date) returns timestamptz
language sql immutable as $$ select (d::timestamp) at time zone 'Asia/Ho_Chi_Minh' $$;

create or replace function public.notif_summary() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp set jit = off as $$
declare me uuid := auth.uid(); p public.profiles; adm boolean; mgr boolean; sc text[]; dm date;
        res jsonb := '[]'::jsonb; hr record; n int; n2 int; t timestamptz; x text; y text; rid bigint;
begin
  if me is null then raise exception 'Chưa đăng nhập'; end if;
  select * into p from public.profiles where id = me;
  if not found then raise exception 'Không tìm thấy hồ sơ tài khoản, liên hệ quản trị viên'; end if;
  if p.locked then raise exception 'Tài khoản đã bị khóa'; end if;
  adm := p.role = 'admin';
  mgr := not adm and p.role = 'manager';
  sc := coalesce(public.my_stages(), '{}');

  -- 1. E-Sign
  if public.esign_tab(me) then
    select count(*), max(greatest(r.sent_at, (select max(z.signed_at) from public.esign_signer z where z.req_id = r.id and z.status = 'da_ky'))),
           min(r.id), min(r.title)
      into n, t, rid, x
      from public.esign_signer s join public.esign_req r on r.id = s.req_id
     where s.user_id = me and s.status = 'cho' and r.status = 'dang_ky'
       and (r.mode = 'par' or s.ord = (select min(s2.ord) from public.esign_signer s2 where s2.req_id = r.id and s2.status = 'cho'));
    if n > 0 then
      res := res || jsonb_build_object('key', 'es_turn', 'cat', 'esign', 'count', n, 'at', t,
        'title', case when n = 1 then 'Hồ sơ chờ bạn ký' else n || ' hồ sơ chờ bạn ký' end,
        'detail', case when n = 1 then x else 'Đã đến lượt bạn ký. Mở để xem và ký từng hồ sơ.' end,
        'link', case when n = 1 then '#/esign/hs-' || rid else '#/esign' end);
    end if;
    select count(*), max(r.done_at), min(r.id), min(r.title) into n, t, rid, x
      from public.esign_req r where r.created_by = me and r.status = 'hoan_tat' and r.done_at > now() - interval '7 days';
    if n > 0 then
      res := res || jsonb_build_object('key', 'es_done', 'cat', 'esign', 'count', n, 'at', t, 'fyi', true,
        'title', case when n = 1 then 'Hồ sơ đã ký xong' else n || ' hồ sơ đã ký xong' end,
        'detail', case when n = 1 then x || ' · đủ chữ ký, tải được PDF đã ký' else 'Hồ sơ bạn tạo đã đủ chữ ký trong 7 ngày qua.' end,
        'link', case when n = 1 then '#/esign/hs-' || rid else '#/esign/toi-tao' end);
    end if;
    select count(*), max(r.done_at), min(r.id), min(r.title), min(r.reason) into n, t, rid, x, y
      from public.esign_req r where r.created_by = me and r.status = 'tu_choi' and r.done_at > now() - interval '7 days';
    if n > 0 then
      res := res || jsonb_build_object('key', 'es_refuse', 'cat', 'esign', 'count', n, 'at', t,
        'title', case when n = 1 then 'Hồ sơ bị từ chối ký' else n || ' hồ sơ bị từ chối ký' end,
        'detail', case when n = 1 then x || coalesce(' · Lý do: ' || y, '') else 'Xem lý do rồi lập hồ sơ mới nếu cần.' end,
        'link', case when n = 1 then '#/esign/hs-' || rid else '#/esign/toi-tao' end);
    end if;
  end if;

  -- 2. Chuyển giao (cùng điều kiện ho_counts; Quản lý không xác nhận được nên không hiện).
  --    Duyệt từ dòng mới nhất, dừng ở 100 dòng hợp lệ: chuông chỉ cần "99+" (số chính xác ở badge tab Nhập tiến độ = ho_counts).
  if not mgr then
    n := 0; t := null;
    for hr in select h.item_id, h.to_stage, h.to_visit, h.created_at as at from public.handover h
               where h.pend > 0 and (adm or h.to_stage = any(sc)) order by h.created_at desc loop
      if exists (select 1 from public.item_sum z where z.item_id = hr.item_id
                  and public.v81_open(z.stg, z.sk, z.stc, z.req, hr.item_id, hr.to_stage, hr.to_visit)) then
        n := n + 1; t := coalesce(t, hr.at);
        exit when n >= 100;
      end if;
    end loop;
    if n > 0 then
      res := res || jsonb_build_object('key', 'ho_in', 'cat', 'ho', 'count', n, 'more', n >= 100, 'at', t, 'link', '#/scan/cho-xac-nhan',
        'title', case when n >= 100 then 'Hơn 99' else n::text end || ' dòng hàng chờ xác nhận',
        'detail', 'Công đoạn trước đã giao. Xác nhận nhận hàng hoặc trả lại.');
    end if;
    select count(*), max(coalesce(h.last_at, h.created_at)) into n, t
      from public.handover h
     where h.ret_seen = false and (adm or h.from_stage = any(sc)) and exists (select 1 from public.items i where i.id = h.item_id);
    if n > 0 then
      res := res || jsonb_build_object('key', 'ho_ret', 'cat', 'ho', 'count', n, 'at', t, 'link', '#/scan/bi-tra-lai',
        'title', n || ' dòng hàng bị trả lại', 'detail', 'Công đoạn sau trả về. Xem lý do và xử lý lại.');
    end if;
    n := 0; t := null;
    for hr in select h.item_id, h.to_stage, h.to_visit, coalesce(h.last_at, h.created_at) as at from public.handover h
               where h.rcv_qty > 0 and (adm or h.to_stage = any(sc)) order by 4 desc loop
      if exists (select 1 from public.item_sum z where z.item_id = hr.item_id
                  and public.v81_open(z.stg, z.sk, z.stc, z.req, hr.item_id, hr.to_stage, hr.to_visit)) then
        n := n + 1; t := coalesce(t, hr.at);
        exit when n >= 100;
      end if;
    end loop;
    if n > 0 then
      res := res || jsonb_build_object('key', 'ho_rcv', 'cat', 'ho', 'count', n, 'more', n >= 100, 'at', t, 'link', '#/scan/da-nhan',
        'title', case when n >= 100 then 'Hơn 99' else n::text end || ' dòng đã nhận, chưa báo tiến độ',
        'detail', 'Đã xác nhận nhận hàng. Báo tiến độ khi làm xong.');
    end if;
  end if;

  -- 3. Hệ thống: LSX trễ hạn (giống trạng thái "Trễ" của Tổng quan) và LSX xong > 7 ngày chưa chuyển Lịch sử
  if adm or mgr then
    select count(*), max(s.due_min_open), min(s.lsx) into n, dm, x
      from public.lsx_summary s where s.due_min_open < public.v8_today();
  else
    select count(*), max(z.m), min(s.lsx) into n, dm, x
      from public.lsx_summary s
      cross join lateral (select min((s.per_stage -> k ->> 'm')::date) as m from unnest(sc) k) z
     where s.per_stage ?| sc and z.m < public.v8_today();
  end if;
  if n > 0 then
    res := res || jsonb_build_object('key', 'lsx_late', 'cat', 'sys', 'count', n, 'at', public.notif_vn_day(dm + 1), 'link', '#/ovw/tre-han',
      'title', case when n = 1 then 'LSX ' || x || ' trễ hạn' else n || ' LSX trễ hạn' end,
      'detail', case when adm or mgr then 'Có bước quá hạn mà chưa xong. Mở Tổng quan, lọc "Trễ".'
                     else 'Có bước quá hạn chưa xong ở công đoạn của bạn. Mở Tổng quan, lọc "Trễ".' end);
  end if;
  select count(*), max(s.done_at), min(s.lsx) into n, t, x
    from public.lsx_summary s where s.done_at < now() - interval '7 days' and (adm or mgr or s.per_stage ?| sc);
  if n > 0 then
    res := res || jsonb_build_object('key', 'lsx_stale', 'cat', 'sys', 'count', n, 'at', t + interval '7 days', 'link', '#/his',
      'title', case when n = 1 then 'LSX ' || x || ' chờ chuyển Lịch sử' else n || ' LSX chờ chuyển Lịch sử' end,
      'detail', 'Đã hoàn thành hơn 7 ngày. Thường do còn BBGH chưa lập.');
  end if;

  return jsonb_build_object('items', res, 'now', now());
end $$;

revoke all on function public.notif_summary(), public.notif_vn_day(date) from public, anon;
grant execute on function public.notif_summary() to authenticated;
$m0008$;
begin
  if to_regclass('public.app_migrations') is null then
    raise exception 'Chưa có bảng app_migrations: chạy 0000_baseline.sql (hoặc cả SG_migrate_v14.sql) trước';
  end if;
  perform pg_advisory_xact_lock(hashtext('public.app_migrations'));
  select m.checksum into old from public.app_migrations m where m.version = v;
  if found then
    raise notice 'Bỏ qua % (%): đã chạy%', v, nm,
      case when old is distinct from md5(b) and old <> 'baseline' then ' — LƯU Ý: nội dung khác bản đã chạy' else '' end;
    return;
  end if;
  execute b;
  insert into public.app_migrations (version, name, checksum) values (v, nm, md5(b));
  raise notice 'Đã chạy % (%)', v, nm;
end $mig$;
