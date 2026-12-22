-- ============================================================================
-- Vá SG v7.1 (04/12/2026): tự chuyển LSX đã xong sang Lịch sử sau 1 ngày + nhắc LSX đã xong quá 7 ngày
-- Chạy SAU supabase_patch_sg_v7.sql. An toàn khi chạy lại nhiều lần. Gói trong một giao dịch.
-- Nên chạy thử trên project phụ trước.
--
-- 1) lsx_done_list(): các LSX mà MỌI chi tiết đã đủ SL/ĐH ở MỌI bước (items.steps), kèm thời điểm hoàn thành
--    (lần ghi tiến độ cuối cùng của LSX).
-- 2) auto_archive_done(p_days): lưu Lịch sử + xóa khỏi bảng đang dùng các LSX đã xong từ p_days ngày trước
--    (mặc định 1 ngày). Dùng lại archive_lsx (v6), nên LSX còn BBGH chưa lập vẫn được giữ lại.
-- 3) lsx_reminders(): LSX đã xong hơn 7 ngày nhưng vẫn chưa chuyển sang Lịch sử, kèm lý do.
-- 4) Hẹn giờ chạy mỗi giờ bằng pg_cron NẾU extension đã bật
--    (Supabase › Database › Extensions › pg_cron; bật xong chạy lại file này để tạo lịch).
-- Bản v8 sau này định nghĩa lại các hàm cùng tên, cùng tham số và kết quả (nhanh hơn nhờ bảng tổng hợp).
-- ============================================================================
begin;

-- 1. LSX đã hoàn thành và thời điểm hoàn thành
create or replace function public.lsx_done_list()
returns table (lsx text, done_at timestamptz)
language sql stable security definer set search_path = public as $$
  select x.lsx,
         coalesce((select max(p.created_at) from public.progress p join public.items i on i.id = p.item_id where i.lsx = x.lsx), now())
    from (select distinct lsx from public.items) x
   where not exists (
     select 1 from public.items j
      where j.lsx = x.lsx and (
            jsonb_typeof(j.steps) is distinct from 'array' or jsonb_array_length(j.steps) = 0
         or exists (select 1 from public.iss_steps(j.steps) st
                     left join public.item_stage_summary s
                       on s.item_id = j.id and s.stage = st.stage and s.visit = st.visit
                    where coalesce(s.qty, 0) < j.qty_required)))
$$;
revoke all on function public.lsx_done_list() from public, anon;
grant execute on function public.lsx_done_list() to authenticated;

-- 2. Tự chuyển LSX đã xong sang Lịch sử
--    Gọi từ ứng dụng: chỉ quản trị viên. Gọi từ pg_cron (không có người đăng nhập): chạy dưới danh nghĩa
--    quản trị viên đầu tiên còn hoạt động, để archive_lsx ghi được người lưu.
create or replace function public.auto_archive_done(p_days int default 1)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare l record; r jsonb; arch text[] := '{}'; blk text[] := '{}'; adm uuid;
begin
  if auth.uid() is null then
    if session_user not in ('postgres', 'supabase_admin') then raise exception 'Chưa đăng nhập'; end if;
    select id into adm from public.profiles where role = 'admin' and not locked order by email limit 1;
    if adm is null then return jsonb_build_object('archived', '[]'::jsonb, 'blocked', '[]'::jsonb, 'note', 'Không có quản trị viên'); end if;
    perform set_config('request.jwt.claim.sub', adm::text, true);
  elsif not public.is_admin() then
    raise exception 'Chỉ quản trị viên được chạy lưu tự động';
  end if;
  for l in select d.lsx from public.lsx_done_list() d
            where d.done_at <= now() - make_interval(days => greatest(coalesce(p_days, 1), 0))
            order by d.done_at
  loop
    r := public.archive_lsx(l.lsx, true, false);
    if coalesce((r ->> 'n')::int, 0) > 0 then arch := arch || l.lsx;
    elsif jsonb_array_length(coalesce(r -> 'blocked', '[]'::jsonb)) > 0 then blk := blk || l.lsx;
    end if;
  end loop;
  return jsonb_build_object('archived', to_jsonb(arch), 'blocked', to_jsonb(blk));
end $$;
revoke all on function public.auto_archive_done(int) from public, anon;
grant execute on function public.auto_archive_done(int) to authenticated;

-- 3. Nhắc LSX đã xong quá 7 ngày mà chưa chuyển sang Lịch sử
create or replace function public.lsx_reminders()
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc text[]; adm boolean;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  adm := public.is_admin(); sc := coalesce(public.my_stages(), '{}');
  return jsonb_build_object('rows', coalesce((
    select jsonb_agg(jsonb_build_object(
             'lsx', d.lsx, 'done_at', d.done_at,
             'days', floor(extract(epoch from now() - d.done_at) / 86400)::int,
             'reason', case when exists (
                 select 1 from public.handover h join public.items i on i.id = h.item_id
                  where i.lsx = d.lsx and h.bbable > 0
                    and (h.to_stage ~* 'giao h[aà]ng' or lower(h.to_stage) ~ '(^|[^[:alpha:]])kho([^[:alpha:]]|$)')
                    and public.bb_avail(h.id) > 0)
               then 'Còn BBGH chưa lập' else 'Chờ lần lưu tự động kế tiếp' end)
           order by d.done_at)
      from public.lsx_done_list() d
     where d.done_at < now() - interval '7 days'
       and (adm or exists (select 1 from public.items i
                            where i.lsx = d.lsx and jsonb_typeof(i.steps) = 'array'
                              and exists (select 1 from jsonb_array_elements_text(i.steps) s where s = any(sc))))
  ), '[]'::jsonb));
end $$;
revoke all on function public.lsx_reminders() from public, anon;
grant execute on function public.lsx_reminders() to authenticated;

-- 4. Hẹn giờ mỗi giờ (phút thứ 5) nếu pg_cron đã bật
do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname = 'sg_auto_archive';
    perform cron.schedule('sg_auto_archive', '5 * * * *', 'select public.auto_archive_done(1)');
  else
    raise notice 'Chưa bật pg_cron: LSX sẽ được chuyển khi quản trị viên mở ứng dụng. Bật pg_cron rồi chạy lại file này để tự động mỗi giờ.';
  end if;
end $$;

commit;
notify pgrst, 'reload schema';

-- KIỂM TRA (tùy chọn):
--   select * from public.lsx_done_list() order by done_at;            -- LSX đã xong và thời điểm xong
--   select jobname, schedule, command from cron.job;                   -- (khi đã bật pg_cron) phải có sg_auto_archive
-- GỠ LỊCH: select cron.unschedule('sg_auto_archive');
