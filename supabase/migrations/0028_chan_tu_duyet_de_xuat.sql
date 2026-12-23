-- =====================================================================
-- 0028_chan_tu_duyet_de_xuat · Phần mềm kế hoạch khối 3 nhà máy · 23/12/2026. Chạy SAU 0027_nguon_lsx. Một giao dịch, chạy lại an toàn.
-- Không sửa file 0000–0027. Quy tắc: docs/quy-tac-nghiep-vu.md mục 2.1a (chốt 23/12/2026).
--   · Người lập Đề xuất LSX KHÔNG được tự duyệt đề xuất của chính mình, kể cả khi là TP KH nhà máy đầu mối.
--   · Dựng lại lsx_proposal_approve (thêm điều kiện, phần còn lại giữ nguyên) và lsx_proposal_list (can_decide = false với đề xuất của mình).
-- =====================================================================
do $mig$
declare v text := '0028'; nm text := 'chan_tu_duyet_de_xuat'; old record; ck text;
  b text := $m0028$
do $$ begin
  if not exists (select 1 from public.app_migrations m where m.version = '0027' and m.name = 'nguon_lsx') then
    raise exception 'Thiếu 0027_nguon_lsx: chạy lần lượt các file trong migrations theo số thứ tự';
  end if;
end $$;

create or replace function public.lsx_proposal_approve(p_id uuid, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare r public.lsx_proposal; res jsonb;
begin
  perform public.perm_need('data.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_active() then raise exception 'Tài khoản chưa được phép dùng phần mềm (bị khóa hoặc chưa đổi mật khẩu)'; end if;
  select * into r from public.lsx_proposal x where x.id = p_id for update;
  if not found then raise exception 'Không tìm thấy đề xuất LSX'; end if;
  if not public.lsx_is_tpkh(r.plant) then
    raise exception 'Chỉ TP kế hoạch của nhà máy đầu mối % được duyệt đề xuất LSX này', r.plant;
  end if;
  if r.status <> 'CHO_DUYET' then
    raise exception 'Đề xuất này đã %, không duyệt lại', case r.status when 'DA_DUYET' then 'được duyệt (' || r.lsx_code || ')' else 'bị từ chối' end;
  end if;
  if r.created_by is not distinct from auth.uid() then
    raise exception 'Không được tự duyệt đề xuất LSX do chính mình lập — nhờ TP kế hoạch khác của nhà máy % duyệt', r.plant;
  end if;
  res := public.lsx_issue(jsonb_build_object('plant', r.plant, 'line', r.line, 'kind', r.kind, 'src', 'BLD', 'purpose', r.purpose,
                                             'order_name', r.order_name, 'note', r.note), r.id, r.created_by, r.created_name);
  update public.lsx_proposal x
     set status = 'DA_DUYET', decided_at = now(), decided_by = auth.uid(), decided_name = public.cfg_me(),
         decide_note = nullif(public.v8_trim(p_note), ''), lsx_code = res ->> 'code'
   where x.id = p_id;
  return res || jsonb_build_object('proposal', p_id);
end $$;

create or replace function public.lsx_proposal_list(p_status text default null, p_limit int default 200) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.perm_need('data.x');
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  return coalesce((select jsonb_agg(to_jsonb(z) order by z.created_at desc) from (
    select x.*, public.lsx_is_tpkh(x.plant) as can_decide,
           (public.lsx_is_tpkh(x.plant) and x.status = 'CHO_DUYET' and x.created_by is distinct from auth.uid()) as can_approve,
           (x.created_by is not distinct from auth.uid()) as mine
      from public.lsx_proposal x
     where p_status is null or x.status = upper(public.v8_trim(p_status))
     order by x.created_at desc
     limit least(greatest(coalesce(p_limit, 200), 1), 500)) z), '[]'::jsonb);
end $$;

do $$ declare f text; begin
  foreach f in array array['lsx_proposal_approve(uuid, text)', 'lsx_proposal_list(text, int)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
$m0028$;
begin
  if to_regclass('public.app_migrations') is null then raise exception 'Chưa có bảng app_migrations: chạy 0000_baseline.sql trước'; end if;
  perform pg_advisory_xact_lock(hashtext('public.app_migrations'));
  ck := md5(replace(b, chr(13), ''));
  select m.name, m.checksum into old from public.app_migrations m where m.version = v;
  if found then
    if old.name is distinct from nm then
      raise exception 'Số % trên máy chủ này đã dùng cho bản “%” nên “%” chưa được chạy. Không có gì thay đổi — báo người lập trình cấp số mới.', v, old.name, nm; end if;
    if old.checksum is distinct from ck then
      raise exception 'Bản % (%) đã chạy có nội dung khác file này. Không có gì thay đổi — báo người lập trình trước khi chạy tiếp.', v, nm; end if;
    raise notice 'Bỏ qua % (%): đã chạy', v, nm;
    return;
  end if;
  execute b;
  insert into public.app_migrations (version, name, checksum) values (v, nm, ck);
  raise notice 'Đã chạy % (%)', v, nm;
end $mig$;
