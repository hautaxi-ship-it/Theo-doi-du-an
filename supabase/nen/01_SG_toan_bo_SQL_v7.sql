-- ============================================================================
-- HỆ THỐNG BÁO CÁO TIẾN ĐỘ SẢN XUẤT (SG) - TOÀN BỘ SQL CỦA APP, gộp theo thứ tự chạy
-- Cập nhật: 03/12/2026 (bản chính v7). Gồm cấu trúc nền + mọi bản vá đến v7 (tối ưu truy vấn, phạm vi công đoạn theo nhóm).
-- Project ĐANG DÙNG (đã chạy bản cũ): KHÔNG chạy file này, chỉ chạy supabase_patch_sg_v7.sql.
-- CHỈ chạy MỘT LẦN trên project TRỐNG (phần 1 là bản dump nên không chạy lại được trên project đã có dữ liệu).
-- Toàn bộ nằm trong một giao dịch: nếu lỗi thì không tạo gì, sửa rồi chạy lại.
-- Từ phần 2 trở đi, từng bản vá riêng lẻ đều an toàn khi chạy lại trên project đang dùng.
-- Chỉ có cấu trúc, KHÔNG có dữ liệu và KHÔNG có khóa/mật khẩu.
-- Không gồm: supabase_patch_sg_rename_kho.sql (chỉ đổi tên dữ liệu "Giao hàng" -> "Kho THCK"
--            của project SG cũ) và supabase_patch_sg_v5.sql (đã được v6 thay thế).
-- ============================================================================
begin;

-- Chặn chạy nhầm trên project ĐÃ CÓ cấu trúc (ví dụ project SG đang dùng): dừng ngay, không thay đổi gì.
do $$ begin
  if to_regclass('public.items') is not null or to_regprocedure('public.admin_delete_user(uuid)') is not null then
    raise exception 'Project này ĐÃ CÓ cấu trúc app, KHÔNG chạy SG_toan_bo_SQL_v7.sql (chỉ dành cho project trống).'
      using hint = 'Chạy file supabase_patch_sg_v7.sql thay thế. Không có gì bị thay đổi.';
  end if;
end $$;

-- ============================================================================
-- PHẦN 1. Cấu trúc nền (bảng, hàm, trigger, chính sách RLS)
-- Nguồn: schema_SG.sql
-- ============================================================================
--
-- PostgreSQL database dump
--


-- Dumped from database version 17.11
-- Dumped by pg_dump version 18.7

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: admin_delete_user(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_delete_user(p_uid uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if not public.is_admin() then raise exception 'Chỉ quản trị viên mới có quyền này'; end if;
  if p_uid = auth.uid() then raise exception 'Không thể xóa chính tài khoản của bạn'; end if;
  delete from auth.users where id = p_uid;
end $$;


--
-- Name: admin_reset_password(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_reset_password(p_uid uuid, p_pass text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'extensions'
    AS $$
begin
  if not public.is_admin() then raise exception 'Chỉ quản trị viên mới có quyền này'; end if;
  if length(coalesce(p_pass,'')) < 6 then raise exception 'Mật khẩu tối thiểu 6 ký tự'; end if;
  update auth.users set encrypted_password = extensions.crypt(p_pass, extensions.gen_salt('bf')), updated_at = now() where id = p_uid;
  delete from auth.sessions where user_id = p_uid;
end $$;


--
-- Name: admin_set_lock(uuid, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_set_lock(p_uid uuid, p_lock boolean) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if not public.is_admin() then raise exception 'Chỉ quản trị viên mới có quyền này'; end if;
  if p_uid = auth.uid() then raise exception 'Không thể khóa chính tài khoản của bạn'; end if;
  update auth.users set banned_until = case when p_lock then now() + interval '100 years' else null end where id = p_uid;
  update public.profiles set locked = p_lock where id = p_uid;
  if p_lock then delete from auth.sessions where user_id = p_uid; end if;
end $$;


--
-- Name: archive_completed_lsx(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.archive_completed_lsx(p_lsx text DEFAULT NULL::text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare n int := 0;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  with it as (
    select i.*,
      (select s.name from public.stages s
        where i.due_dates = '{}'::jsonb or jsonb_exists(i.due_dates, s.name)
        order by s.seq desc limit 1) as last_stage
    from public.items i
    where p_lsx is null or i.lsx = p_lsx
  ), chk as (
    select it.*,
      coalesce((select sum(p.qty) from public.progress p where p.item_id = it.id and p.stage = it.last_stage), 0) as done_qty
    from it
  ), done_lsx as (
    select lsx from chk group by lsx
    having bool_and(last_stage is not null and done_qty >= qty_required)
  ), snap as (
    select c.lsx,
      count(*)::int as total_items,
      sum(c.qty_required) as total_qty,
      (select min(p.created_at) from public.progress p join public.items x on x.id = p.item_id where x.lsx = c.lsx) as started_at,
      coalesce((select max(p.created_at) from public.progress p join public.items x on x.id = p.item_id where x.lsx = c.lsx), now()) as completed_at,
      jsonb_agg(jsonb_build_object(
        'po', c.po, 'receiver', c.receiver, 'item_no', c.item_no, 'part_code', c.part_code,
        'part_name', c.part_name, 'qty', c.qty_required, 'due_dates', c.due_dates,
        'cum', (select coalesce(jsonb_object_agg(z.stage, z.q), '{}'::jsonb)
                from (select stage, sum(qty) as q from public.progress where item_id = c.id group by stage) z)
      ) order by c.po, c.item_no, c.part_code) as payload
    from chk c
    where c.lsx in (select lsx from done_lsx)
    group by c.lsx
  )
  insert into public.lsx_history(lsx, total_items, total_qty, started_at, completed_at, payload, archived_by)
  select lsx, total_items, total_qty, started_at, completed_at, payload, auth.uid() from snap
  on conflict (lsx) do nothing;
  get diagnostics n = row_count;
  return n;
end $$;


--
-- Name: handle_new_user(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.handle_new_user() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  insert into public.profiles(id, email, full_name, role)
  values (new.id, new.email, split_part(new.email,'@',1),
          case when split_part(new.email,'@',1) = '2208807' then 'admin' else 'user' end)
  on conflict (id) do nothing;
  return new;
end $$;


--
-- Name: has_perm(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.has_perm(p text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce((
    select case
      when role = 'admin' then true
      when locked then false
      else coalesce((perms->'acts'->>p)::boolean, p = 'bbgh')
    end
    from public.profiles where id = auth.uid()
  ), false)
$$;


--
-- Name: is_admin(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.is_admin() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ select exists(select 1 from public.profiles where id = auth.uid() and role = 'admin') $$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: app_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.app_settings (
    key text NOT NULL,
    value jsonb DEFAULT '{}'::jsonb NOT NULL,
    updated_at timestamp with time zone DEFAULT now(),
    updated_by uuid DEFAULT auth.uid()
);


--
-- Name: items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.items (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    lsx text NOT NULL,
    po text DEFAULT ''::text NOT NULL,
    receiver text DEFAULT ''::text,
    item_no text DEFAULT ''::text NOT NULL,
    part_code text NOT NULL,
    qty_required numeric NOT NULL,
    due_dates jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    part_name text DEFAULT ''::text NOT NULL,
    process_id uuid,
    qty_per_product integer DEFAULT 1 NOT NULL,
    steps jsonb,
    delivery_date date,
    CONSTRAINT items_qty_per_product_pos CHECK ((qty_per_product > 0)),
    CONSTRAINT items_qty_required_check CHECK ((qty_required > (0)::numeric))
);


--
-- Name: lsx_history; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.lsx_history (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    lsx text NOT NULL,
    total_items integer NOT NULL,
    total_qty numeric NOT NULL,
    started_at timestamp with time zone,
    completed_at timestamp with time zone NOT NULL,
    payload jsonb NOT NULL,
    archived_by uuid DEFAULT auth.uid(),
    created_at timestamp with time zone DEFAULT now()
);


--
-- Name: processes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.processes (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    stages text[] DEFAULT '{}'::text[] NOT NULL,
    seq integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: profiles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.profiles (
    id uuid NOT NULL,
    email text,
    full_name text,
    role text DEFAULT 'user'::text NOT NULL,
    stage text,
    locked boolean DEFAULT false NOT NULL,
    perms jsonb,
    CONSTRAINT profiles_role_check CHECK ((role = ANY (ARRAY['admin'::text, 'user'::text])))
);


--
-- Name: progress; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.progress (
    id bigint NOT NULL,
    item_id uuid NOT NULL,
    stage text NOT NULL,
    qty numeric NOT NULL,
    user_id uuid DEFAULT auth.uid(),
    created_at timestamp with time zone DEFAULT now(),
    visit integer DEFAULT 1 NOT NULL
);


--
-- Name: progress_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.progress ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.progress_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: stages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.stages (
    name text NOT NULL,
    seq integer NOT NULL
);


--
-- Name: v_progress; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_progress WITH (security_invoker='true') AS
 SELECT item_id,
    stage,
    sum(qty) AS qty
   FROM public.progress
  GROUP BY item_id, stage;


--
-- Name: v_progress_step; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_progress_step WITH (security_invoker='true') AS
 SELECT item_id,
    stage,
    visit,
    sum(qty) AS qty
   FROM public.progress
  GROUP BY item_id, stage, visit;


--
-- Name: app_settings app_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.app_settings
    ADD CONSTRAINT app_settings_pkey PRIMARY KEY (key);


--
-- Name: items items_lsx_po_item_no_part_code_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.items
    ADD CONSTRAINT items_lsx_po_item_no_part_code_key UNIQUE (lsx, po, item_no, part_code);


--
-- Name: items items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.items
    ADD CONSTRAINT items_pkey PRIMARY KEY (id);


--
-- Name: lsx_history lsx_history_lsx_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lsx_history
    ADD CONSTRAINT lsx_history_lsx_key UNIQUE (lsx);


--
-- Name: lsx_history lsx_history_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lsx_history
    ADD CONSTRAINT lsx_history_pkey PRIMARY KEY (id);


--
-- Name: processes processes_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.processes
    ADD CONSTRAINT processes_name_key UNIQUE (name);


--
-- Name: processes processes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.processes
    ADD CONSTRAINT processes_pkey PRIMARY KEY (id);


--
-- Name: profiles profiles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_pkey PRIMARY KEY (id);


--
-- Name: progress progress_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.progress
    ADD CONSTRAINT progress_pkey PRIMARY KEY (id);


--
-- Name: stages stages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stages
    ADD CONSTRAINT stages_pkey PRIMARY KEY (name);


--
-- Name: progress_item_id_stage_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX progress_item_id_stage_idx ON public.progress USING btree (item_id, stage);


--
-- Name: items items_process_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.items
    ADD CONSTRAINT items_process_id_fkey FOREIGN KEY (process_id) REFERENCES public.processes(id) ON DELETE SET NULL;


--
-- Name: profiles profiles_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;


--
-- Name: profiles profiles_stage_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_stage_fkey FOREIGN KEY (stage) REFERENCES public.stages(name) ON UPDATE CASCADE ON DELETE SET NULL;


--
-- Name: progress progress_item_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.progress
    ADD CONSTRAINT progress_item_id_fkey FOREIGN KEY (item_id) REFERENCES public.items(id) ON DELETE CASCADE;


--
-- Name: progress progress_stage_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.progress
    ADD CONSTRAINT progress_stage_fkey FOREIGN KEY (stage) REFERENCES public.stages(name) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: lsx_history admin delete history; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin delete history" ON public.lsx_history FOR DELETE TO authenticated USING (public.is_admin());


--
-- Name: items admin items; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin items" ON public.items TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());


--
-- Name: profiles admin profiles; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin profiles" ON public.profiles FOR UPDATE TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());


--
-- Name: progress admin progress; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin progress" ON public.progress FOR DELETE TO authenticated USING (public.is_admin());


--
-- Name: stages admin stages; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin stages" ON public.stages TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());


--
-- Name: app_settings admin write settings; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin write settings" ON public.app_settings TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());


--
-- Name: app_settings; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.app_settings ENABLE ROW LEVEL SECURITY;

--
-- Name: progress insert own progress; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "insert own progress" ON public.progress FOR INSERT TO authenticated WITH CHECK ((user_id = auth.uid()));


--
-- Name: items; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.items ENABLE ROW LEVEL SECURITY;

--
-- Name: lsx_history; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.lsx_history ENABLE ROW LEVEL SECURITY;

--
-- Name: items perm delete items; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "perm delete items" ON public.items FOR DELETE TO authenticated USING (public.has_perm('delete'::text));


--
-- Name: items perm import items insert; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "perm import items insert" ON public.items FOR INSERT TO authenticated WITH CHECK (public.has_perm('import'::text));


--
-- Name: items perm import items update; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "perm import items update" ON public.items FOR UPDATE TO authenticated USING (public.has_perm('import'::text)) WITH CHECK (public.has_perm('import'::text));


--
-- Name: processes; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.processes ENABLE ROW LEVEL SECURITY;

--
-- Name: processes processes admin write; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "processes admin write" ON public.processes TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.profiles p
  WHERE ((p.id = auth.uid()) AND (p.role = 'admin'::text))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM public.profiles p
  WHERE ((p.id = auth.uid()) AND (p.role = 'admin'::text)))));


--
-- Name: processes processes read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "processes read" ON public.processes FOR SELECT TO authenticated USING (true);


--
-- Name: profiles; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

--
-- Name: progress; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.progress ENABLE ROW LEVEL SECURITY;

--
-- Name: lsx_history read history; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "read history" ON public.lsx_history FOR SELECT TO authenticated USING (true);


--
-- Name: items read items; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "read items" ON public.items FOR SELECT TO authenticated USING (true);


--
-- Name: profiles read profiles; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "read profiles" ON public.profiles FOR SELECT TO authenticated USING (true);


--
-- Name: progress read progress; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "read progress" ON public.progress FOR SELECT TO authenticated USING (true);


--
-- Name: app_settings read settings; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "read settings" ON public.app_settings FOR SELECT TO authenticated USING (true);


--
-- Name: stages read stages; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "read stages" ON public.stages FOR SELECT TO authenticated USING (true);


--
-- Name: stages; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.stages ENABLE ROW LEVEL SECURITY;

--
-- Name: stages stages admin update; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "stages admin update" ON public.stages FOR UPDATE TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.profiles p
  WHERE ((p.id = auth.uid()) AND (p.role = 'admin'::text))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM public.profiles p
  WHERE ((p.id = auth.uid()) AND (p.role = 'admin'::text)))));


--
-- Name: progress undo own recent progress; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "undo own recent progress" ON public.progress FOR DELETE TO authenticated USING (((user_id = auth.uid()) AND (created_at > (now() - '00:10:00'::interval))));


--
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: -
--

GRANT USAGE ON SCHEMA public TO postgres;
GRANT USAGE ON SCHEMA public TO anon;
GRANT USAGE ON SCHEMA public TO authenticated;
GRANT USAGE ON SCHEMA public TO service_role;


--
-- Name: FUNCTION admin_delete_user(p_uid uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.admin_delete_user(p_uid uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.admin_delete_user(p_uid uuid) TO authenticated;


--
-- Name: FUNCTION admin_reset_password(p_uid uuid, p_pass text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.admin_reset_password(p_uid uuid, p_pass text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.admin_reset_password(p_uid uuid, p_pass text) TO authenticated;


--
-- Name: FUNCTION admin_set_lock(p_uid uuid, p_lock boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.admin_set_lock(p_uid uuid, p_lock boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.admin_set_lock(p_uid uuid, p_lock boolean) TO authenticated;


--
-- Name: FUNCTION archive_completed_lsx(p_lsx text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.archive_completed_lsx(p_lsx text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.archive_completed_lsx(p_lsx text) TO authenticated;


--
-- Name: FUNCTION has_perm(p text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.has_perm(p text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.has_perm(p text) TO authenticated;


--
-- Name: TABLE app_settings; Type: ACL; Schema: public; Owner: -
--

GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.app_settings TO anon;
GRANT ALL ON TABLE public.app_settings TO authenticated;
GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.app_settings TO service_role;


--
-- Name: TABLE items; Type: ACL; Schema: public; Owner: -
--

GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.items TO anon;
GRANT ALL ON TABLE public.items TO authenticated;
GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.items TO service_role;


--
-- Name: TABLE lsx_history; Type: ACL; Schema: public; Owner: -
--

GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.lsx_history TO anon;
GRANT ALL ON TABLE public.lsx_history TO authenticated;
GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.lsx_history TO service_role;


--
-- Name: TABLE processes; Type: ACL; Schema: public; Owner: -
--

GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.processes TO anon;
GRANT ALL ON TABLE public.processes TO authenticated;
GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.processes TO service_role;


--
-- Name: TABLE profiles; Type: ACL; Schema: public; Owner: -
--

GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.profiles TO anon;
GRANT ALL ON TABLE public.profiles TO authenticated;
GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.profiles TO service_role;


--
-- Name: TABLE progress; Type: ACL; Schema: public; Owner: -
--

GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.progress TO anon;
GRANT ALL ON TABLE public.progress TO authenticated;
GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.progress TO service_role;


--
-- Name: SEQUENCE progress_id_seq; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT,USAGE ON SEQUENCE public.progress_id_seq TO authenticated;


--
-- Name: TABLE stages; Type: ACL; Schema: public; Owner: -
--

GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.stages TO anon;
GRANT ALL ON TABLE public.stages TO authenticated;
GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.stages TO service_role;


--
-- Name: TABLE v_progress; Type: ACL; Schema: public; Owner: -
--

GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.v_progress TO anon;
GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.v_progress TO authenticated;
GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.v_progress TO service_role;


--
-- Name: TABLE v_progress_step; Type: ACL; Schema: public; Owner: -
--

GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.v_progress_step TO anon;
GRANT ALL ON TABLE public.v_progress_step TO authenticated;
GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.v_progress_step TO service_role;


--

-- Trigger tự tạo hồ sơ (profiles) khi có tài khoản mới (nằm ngoài schema public nên dump không có)
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- ============================================================================
-- PHẦN 2. SL/SP của chi tiết
-- Nguồn: supabase_patch_sync.sql
-- ============================================================================
-- Vá: SL/SP (số lượng chi tiết trên 1 sản phẩm) phục vụ báo cáo đồng bộ theo LSX
-- Chạy trong Supabase > SQL Editor (chạy lại nhiều lần vẫn an toàn)
alter table public.items add column if not exists qty_per_product int not null default 1;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'items_qty_per_product_pos') then
    alter table public.items add constraint items_qty_per_product_pos check (qty_per_product > 0);
  end if;
end $$;
-- Lưu ý: cột qty_required vẫn là SL/ĐH (số lượng tổng cần sản xuất), chỉ đổi tên hiển thị trên giao diện.

-- ============================================================================
-- PHẦN 3. Thông số vật liệu / kích thước
-- Nguồn: supabase_patch_specs.sql
-- ============================================================================
-- Vá: thông số vật liệu / kích thước của chi tiết (import Excel, Lệnh & In QR, nhãn, Scan kiểm tra, Quét tiến độ)
-- Chạy trong Supabase › SQL Editor trên CẢ HAI project. An toàn khi chạy lại nhiều lần.
alter table public.items add column if not exists material text;   -- Vật liệu
alter table public.items add column if not exists dim_l    text;   -- Dài
alter table public.items add column if not exists dim_w    text;   -- Rộng
alter table public.items add column if not exists dim_t    text;   -- Dày
alter table public.items add column if not exists shape    text;   -- Hình/Hộp
alter table public.items add column if not exists dn       text;   -- Dn
alter table public.items add column if not exists dt       text;   -- DT

-- ============================================================================
-- PHẦN 4. Nhân viên gắn nhiều công đoạn
-- Nguồn: supabase_patch_stages.sql
-- ============================================================================
-- Vá: một nhân viên được gắn nhiều công đoạn
-- Chạy trong Supabase › SQL Editor (an toàn khi chạy lại). Cột cũ "stage" giữ nguyên (công đoạn đầu tiên).
alter table public.profiles add column if not exists stages text[] not null default '{}';
update public.profiles set stages = array[stage] where stage is not null and stages = '{}';

-- ============================================================================
-- PHẦN 5. Trình tự bước, kế hoạch giao hàng, đơn vị giao nhận
-- Nguồn: supabase_patch_steps.sql
-- ============================================================================
-- Vá: kế hoạch giao hàng, trình tự bước (công đoạn lặp lại), quản lý đơn vị giao nhận
-- Chạy trong Supabase › SQL Editor. An toàn khi chạy lại nhiều lần.

alter table public.items    add column if not exists steps         jsonb;   -- ["Giao hàng","ED","Giao hàng"]
alter table public.items    add column if not exists delivery_date date;    -- kế hoạch giao hàng
alter table public.progress add column if not exists visit         int not null default 1;  -- lần đi qua công đoạn

-- Tiến độ theo từng lần đi qua công đoạn (v_progress cũ giữ nguyên, là tổng các lần)
create or replace view public.v_progress_step with (security_invoker = true) as
  select item_id, stage, visit, sum(qty) as qty
  from public.progress
  group by item_id, stage, visit;
grant select on public.v_progress_step to authenticated;

-- Danh sách đơn vị giao nhận lưu trong app_settings (khóa 'units').
-- Chỉ tạo bảng/policy khi chưa có; nếu đã chạy supabase_patch_bbgh.sql thì phần này không đổi gì.
create table if not exists public.app_settings (
  key text primary key, value jsonb, updated_at timestamptz default now());
alter table public.app_settings enable row level security;
do $$ begin
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='app_settings') then
    create policy "settings read" on public.app_settings for select to authenticated using (true);
    create policy "settings admin write" on public.app_settings for all to authenticated
      using (exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin'))
      with check (exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin'));
  end if;
end $$;

-- ============================================================================
-- PHẦN 6. Chuyển giao & xác nhận giữa công đoạn
-- Nguồn: supabase_patch_handover.sql
-- ============================================================================
-- Chuyển giao & xác nhận giữa các công đoạn (chạy 1 lần trong Supabase › SQL Editor, trên cả hai project)
-- Công đoạn trước lưu tiến độ -> tạo lô "chờ xác nhận" cho công đoạn kế tiếp.
-- Công đoạn kế tiếp xác nhận (ghi tiến độ của mình, không cần quét lại) hoặc trả lại kèm lý do (trừ số lượng của công đoạn trước).

create table if not exists public.handover (
  id         bigint generated always as identity primary key,
  batch_id   uuid not null default gen_random_uuid(),
  item_id    uuid not null references public.items(id) on delete cascade,
  from_stage text not null,
  from_visit integer not null default 1,
  to_stage   text not null,
  to_visit   integer not null default 1,
  qty        numeric not null check (qty > 0),
  conf_qty   numeric not null default 0,
  ret_qty    numeric not null default 0,
  pend       numeric generated always as (qty - conf_qty - ret_qty) stored,
  from_pid   bigint,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  last_by    uuid,
  last_at    timestamptz,
  last_note  text,
  ret_seen   boolean not null default true,
  log        jsonb not null default '[]'::jsonb,
  check (conf_qty >= 0 and ret_qty >= 0 and conf_qty + ret_qty <= qty)
);
create index if not exists handover_to_idx   on public.handover (to_stage)   where pend > 0;
create index if not exists handover_from_idx on public.handover (from_stage) where ret_seen = false;
create index if not exists handover_item_idx on public.handover (item_id);

alter table public.handover enable row level security;
drop policy if exists "read handover"   on public.handover;
drop policy if exists "insert handover" on public.handover;
drop policy if exists "delete handover" on public.handover;
create policy "read handover"   on public.handover for select to authenticated using (true);
create policy "insert handover" on public.handover for insert to authenticated with check (created_by = auth.uid());
create policy "delete handover" on public.handover for delete to authenticated using (created_by = auth.uid() or public.is_admin());
grant select, insert, delete on public.handover to authenticated;

-- người dùng thuộc công đoạn? (admin luôn được)
create or replace function public.ho_can(p_stage text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_admin() or exists (
    select 1 from public.profiles p
    where p.id = auth.uid()
      and (p.stage = p_stage or coalesce(to_jsonb(p) -> 'stages', '[]'::jsonb) ? p_stage));
$$;

-- Xác nhận: p = [{"id":1,"qty":5,"ns":"ED","nv":1}, ...]  (ns/nv = công đoạn kế tiếp nếu còn)
create or replace function public.confirm_handovers(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare e jsonb; h public.handover; q numeric; pid bigint; req numeric; cur numeric; n int := 0; b uuid := gen_random_uuid();
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  for e in select * from jsonb_array_elements(p) loop
    select * into h from public.handover where id = (e->>'id')::bigint for update;
    if not found then raise exception 'Không tìm thấy dòng chuyển giao #%', e->>'id'; end if;
    if not public.ho_can(h.to_stage) then raise exception 'Bạn không thuộc công đoạn % nên không xác nhận được', h.to_stage; end if;
    q := (e->>'qty')::numeric;
    if q is null or q <= 0 then raise exception 'Số lượng xác nhận phải lớn hơn 0'; end if;
    if q > h.pend then raise exception 'Số lượng xác nhận (%) vượt số đang chờ (%) của dòng #%', q, h.pend, h.id; end if;
    select qty_required into req from public.items where id = h.item_id;
    select coalesce(sum(qty), 0) into cur from public.progress where item_id = h.item_id and stage = h.to_stage and visit = h.to_visit;
    if cur + q > req then raise exception 'Vượt SL/ĐH tại công đoạn %: đã % + % > %', h.to_stage, cur, q, req; end if;
    insert into public.progress (item_id, stage, qty, visit) values (h.item_id, h.to_stage, q, h.to_visit) returning id into pid;
    update public.handover set conf_qty = conf_qty + q, last_by = auth.uid(), last_at = now(),
      log = log || jsonb_build_array(jsonb_build_object('t', now(), 'by', auth.uid(), 'a', 'confirm', 'q', q))
      where id = h.id;
    if nullif(e->>'ns', '') is not null then
      insert into public.handover (batch_id, item_id, from_stage, from_visit, to_stage, to_visit, qty, from_pid)
      values (b, h.item_id, h.to_stage, h.to_visit, e->>'ns', coalesce((e->>'nv')::int, 1), q, pid);
    end if;
    n := n + 1;
  end loop;
  return jsonb_build_object('n', n);
end $$;

-- Trả lại: p = [{"id":1,"qty":2,"note":"Sai kích thước"}, ...]; trừ số lượng của công đoạn trước
create or replace function public.return_handovers(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare e jsonb; h public.handover; q numeric; note text; cur numeric; n int := 0;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  for e in select * from jsonb_array_elements(p) loop
    select * into h from public.handover where id = (e->>'id')::bigint for update;
    if not found then raise exception 'Không tìm thấy dòng chuyển giao #%', e->>'id'; end if;
    if not public.ho_can(h.to_stage) then raise exception 'Bạn không thuộc công đoạn % nên không trả lại được', h.to_stage; end if;
    q := (e->>'qty')::numeric; note := btrim(coalesce(e->>'note', ''));
    if note = '' then raise exception 'Cần nhập lý do trả lại'; end if;
    if q is null or q <= 0 then raise exception 'Số lượng trả lại phải lớn hơn 0'; end if;
    if q > h.pend then raise exception 'Số lượng trả lại (%) vượt số đang chờ (%) của dòng #%', q, h.pend, h.id; end if;
    select coalesce(sum(qty), 0) into cur from public.progress where item_id = h.item_id and stage = h.from_stage and visit = h.from_visit;
    insert into public.progress (item_id, stage, qty, visit) values (h.item_id, h.from_stage, -least(q, greatest(cur, 0)), h.from_visit);
    update public.handover set ret_qty = ret_qty + q, ret_seen = false, last_by = auth.uid(), last_at = now(), last_note = note,
      log = log || jsonb_build_array(jsonb_build_object('t', now(), 'by', auth.uid(), 'a', 'return', 'q', q, 'note', note))
      where id = h.id;
    n := n + 1;
  end loop;
  return jsonb_build_object('n', n);
end $$;

-- Công đoạn trước đã xem thông báo trả lại
create or replace function public.ack_handovers(p_ids bigint[]) returns void
language sql security definer set search_path = public as $$
  update public.handover set ret_seen = true where id = any(p_ids) and public.ho_can(from_stage);
$$;

grant execute on function public.confirm_handovers(jsonb), public.return_handovers(jsonb), public.ack_handovers(bigint[]), public.ho_can(text) to authenticated;

-- ============================================================================
-- PHẦN 7. Chỉ xác nhận + theo dõi BBGH
-- Nguồn: supabase_patch_handover2.sql
-- ============================================================================
-- Bổ sung chuyển giao: "Chỉ xác nhận (chưa báo tiến độ)" và theo dõi số đã lập BBGH.
-- Chạy SAU supabase_patch_handover.sql, trên cả hai project.

alter table public.handover
  add column if not exists rcv_qty numeric not null default 0,   -- đã nhận, chưa báo tiến độ
  add column if not exists bb_qty  numeric not null default 0;   -- đã đưa vào BBGH

drop index if exists public.handover_to_idx;
do $$ declare c text; begin
  for c in select conname from pg_constraint where conrelid = 'public.handover'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%conf_qty%' loop
    execute format('alter table public.handover drop constraint %I', c);
  end loop;
end $$;
alter table public.handover drop column if exists pend;
alter table public.handover drop column if exists bbable;
alter table public.handover add column pend   numeric generated always as (qty - conf_qty - ret_qty - rcv_qty) stored;
alter table public.handover add column bbable numeric generated always as (conf_qty + rcv_qty - bb_qty) stored;
alter table public.handover add constraint handover_bal check (
  conf_qty >= 0 and ret_qty >= 0 and rcv_qty >= 0 and bb_qty >= 0
  and conf_qty + ret_qty + rcv_qty <= qty and bb_qty <= conf_qty + rcv_qty);
create index if not exists handover_to_idx  on public.handover (to_stage) where pend > 0;
create index if not exists handover_rcv_idx on public.handover (to_stage) where rcv_qty > 0;
create index if not exists handover_bb_idx  on public.handover (to_stage) where bbable > 0;

-- Lịch sử BBGH đã lập từ các lô chuyển giao
create table if not exists public.bbgh_log (
  id         bigint generated always as identity primary key,
  no         text not null,
  bb_date    date,
  rcv_name   text,
  n          integer not null,
  total      numeric not null,
  rows       jsonb not null,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
alter table public.bbgh_log enable row level security;
drop policy if exists "read bbgh_log" on public.bbgh_log;
create policy "read bbgh_log" on public.bbgh_log for select to authenticated using (true);
grant select on public.bbgh_log to authenticated;

-- Chỉ xác nhận (biên nhận), không ghi tiến độ: p = [{"id":1,"qty":5}]
create or replace function public.receive_handovers(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare e jsonb; h public.handover; q numeric; n int := 0;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  for e in select * from jsonb_array_elements(p) loop
    select * into h from public.handover where id = (e->>'id')::bigint for update;
    if not found then raise exception 'Không tìm thấy dòng chuyển giao #%', e->>'id'; end if;
    if not public.ho_can(h.to_stage) then raise exception 'Bạn không thuộc công đoạn % nên không xác nhận được', h.to_stage; end if;
    q := (e->>'qty')::numeric;
    if q is null or q <= 0 then raise exception 'Số lượng phải lớn hơn 0'; end if;
    if q > h.pend then raise exception 'Số lượng (%) vượt số đang chờ (%) của dòng #%', q, h.pend, h.id; end if;
    update public.handover set rcv_qty = rcv_qty + q, last_by = auth.uid(), last_at = now(),
      log = log || jsonb_build_array(jsonb_build_object('t', now(), 'by', auth.uid(), 'a', 'receive', 'q', q)) where id = h.id;
    n := n + 1;
  end loop;
  return jsonb_build_object('n', n);
end $$;

-- Báo tiến độ cho phần đã nhận: p = [{"id":1,"qty":5,"ns":"ED","nv":1}]
create or replace function public.report_received(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare e jsonb; h public.handover; q numeric; pid bigint; req numeric; cur numeric; n int := 0; b uuid := gen_random_uuid();
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  for e in select * from jsonb_array_elements(p) loop
    select * into h from public.handover where id = (e->>'id')::bigint for update;
    if not found then raise exception 'Không tìm thấy dòng chuyển giao #%', e->>'id'; end if;
    if not public.ho_can(h.to_stage) then raise exception 'Bạn không thuộc công đoạn % nên không báo tiến độ được', h.to_stage; end if;
    q := (e->>'qty')::numeric;
    if q is null or q <= 0 then raise exception 'Số lượng phải lớn hơn 0'; end if;
    if q > h.rcv_qty then raise exception 'Số lượng (%) vượt số đã nhận chưa báo (%) của dòng #%', q, h.rcv_qty, h.id; end if;
    select qty_required into req from public.items where id = h.item_id;
    select coalesce(sum(qty), 0) into cur from public.progress where item_id = h.item_id and stage = h.to_stage and visit = h.to_visit;
    if cur + q > req then raise exception 'Vượt SL/ĐH tại công đoạn %: đã % + % > %', h.to_stage, cur, q, req; end if;
    insert into public.progress (item_id, stage, qty, visit) values (h.item_id, h.to_stage, q, h.to_visit) returning id into pid;
    update public.handover set rcv_qty = rcv_qty - q, conf_qty = conf_qty + q, last_by = auth.uid(), last_at = now(),
      log = log || jsonb_build_array(jsonb_build_object('t', now(), 'by', auth.uid(), 'a', 'report', 'q', q)) where id = h.id;
    if nullif(e->>'ns', '') is not null then
      insert into public.handover (batch_id, item_id, from_stage, from_visit, to_stage, to_visit, qty, from_pid)
      values (b, h.item_id, h.to_stage, h.to_visit, e->>'ns', coalesce((e->>'nv')::int, 1), q, pid);
    end if;
    n := n + 1;
  end loop;
  return jsonb_build_object('n', n);
end $$;

-- Ghi nhận BBGH: p = [{"id":1,"qty":5}], hdr = {"no":"...","date":"2026-11-20","rcv":"Tên đơn vị nhận"}
create or replace function public.make_bbgh(p jsonb, hdr jsonb) returns bigint
language plpgsql security definer set search_path = public as $$
declare e jsonb; h public.handover; q numeric; tot numeric := 0; n int := 0; rows jsonb := '[]'::jsonb; lid bigint;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  for e in select * from jsonb_array_elements(p) loop
    select * into h from public.handover where id = (e->>'id')::bigint for update;
    if not found then raise exception 'Không tìm thấy dòng chuyển giao #%', e->>'id'; end if;
    if not public.ho_can(h.to_stage) then raise exception 'Bạn không thuộc công đoạn % nên không lập BBGH được', h.to_stage; end if;
    q := (e->>'qty')::numeric;
    if q is null or q <= 0 then raise exception 'Số lượng BBGH phải lớn hơn 0'; end if;
    if q > h.bbable then raise exception 'Số lượng BBGH (%) vượt số đã xác nhận còn lại (%) của dòng #%', q, h.bbable, h.id; end if;
    update public.handover set bb_qty = bb_qty + q, last_by = auth.uid(), last_at = now(),
      log = log || jsonb_build_array(jsonb_build_object('t', now(), 'by', auth.uid(), 'a', 'bbgh', 'q', q, 'no', hdr->>'no')) where id = h.id;
    rows := rows || jsonb_build_array(jsonb_build_object('id', h.id, 'item_id', h.item_id, 'qty', q, 'lsx', e->>'lsx', 'code', e->>'code'));
    tot := tot + q; n := n + 1;
  end loop;
  insert into public.bbgh_log (no, bb_date, rcv_name, n, total, rows)
  values (coalesce(hdr->>'no', ''), nullif(hdr->>'date', '')::date, hdr->>'rcv', n, tot, rows) returning id into lid;
  return lid;
end $$;

grant execute on function public.receive_handovers(jsonb), public.report_received(jsonb), public.make_bbgh(jsonb, jsonb) to authenticated;

-- ============================================================================
-- PHẦN 8. Xóa dòng đã nhận chưa báo
-- Nguồn: supabase_patch_handover3.sql
-- ============================================================================
-- Vá: admin xóa dòng "Đã nhận, chưa báo". Chạy SAU supabase_patch_handover2.sql, trên cả hai project.
-- Chỉ xóa bản ghi "đã nhận" (rcv_qty); tiến độ đã báo ở công đoạn gửi giữ nguyên.
-- Không xóa được dòng đã lập BBGH (bb_qty > 0).
create or replace function public.delete_received(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare e jsonb; h public.handover; n int := 0;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_admin() then raise exception 'Chỉ quản trị viên được xóa'; end if;
  for e in select * from jsonb_array_elements(p) loop
    select * into h from public.handover where id = (e->>'id')::bigint for update;
    if not found then raise exception 'Không tìm thấy dòng chuyển giao #%', e->>'id'; end if;
    if h.rcv_qty <= 0 then raise exception 'Dòng #% không còn số lượng đã nhận chưa báo', h.id; end if;
    if h.bb_qty > 0 then raise exception 'Dòng #% đã lập BBGH, không xóa được', h.id; end if;
    if h.qty - h.rcv_qty <= 0 then
      delete from public.handover where id = h.id;
    else
      update public.handover set qty = qty - rcv_qty, rcv_qty = 0, last_by = auth.uid(), last_at = now(),
        log = log || jsonb_build_array(jsonb_build_object('t', now(), 'by', auth.uid(), 'a', 'delete_received', 'q', h.rcv_qty))
      where id = h.id;
    end if;
    n := n + 1;
  end loop;
  return jsonb_build_object('n', n);
end $$;
grant execute on function public.delete_received(jsonb) to authenticated;

-- ============================================================================
-- PHẦN 9. Bảng lũy kế item_stage_summary + trigger, lọc/phân trang trên server
-- Nguồn: supabase_patch_sg_server.sql
-- ============================================================================
-- ============================================================================
-- Vá máy chủ: bảng lũy kế item_stage_summary + trigger, lọc/phân trang trên server
-- Chạy MỘT LẦN trong Supabase › SQL Editor (an toàn khi chạy lại). Đã bao gồm nội dung
-- của supabase_patch_steps.sql nên không cần chạy file đó nữa.
-- ============================================================================

-- 0. Cột cần có ---------------------------------------------------------------
alter table public.items    add column if not exists steps         jsonb;   -- ["Giao hàng","ED","Giao hàng"]
alter table public.items    add column if not exists delivery_date date;    -- kế hoạch giao hàng
alter table public.progress add column if not exists visit         int not null default 1;

lock table public.progress in share row exclusive mode;   -- giữ số liệu nhất quán trong lúc chuyển đổi

-- 1. Chuẩn hóa: mọi chi tiết đều có steps (để lọc theo công đoạn ngay trên server) ----
update public.items i set steps = to_jsonb(p.stages)
  from public.processes p
 where (i.steps is null or jsonb_typeof(i.steps) <> 'array' or jsonb_array_length(i.steps) = 0)
   and i.process_id = p.id and jsonb_typeof(to_jsonb(p.stages)) = 'array' and jsonb_array_length(to_jsonb(p.stages)) > 0;

update public.items i set steps = coalesce(
    (select jsonb_agg(s.name order by s.seq) from public.stages s
      where jsonb_typeof(i.due_dates) = 'object' and i.due_dates <> '{}'::jsonb and jsonb_exists(i.due_dates, s.name)),
    (select jsonb_agg(s.name order by s.seq) from public.stages s))
 where i.steps is null or jsonb_typeof(i.steps) <> 'array' or jsonb_array_length(i.steps) = 0;

update public.items i set delivery_date = (
    select max(e.v::date) from jsonb_each_text(i.due_dates) e(k, v) where e.v ~ '^\d{4}-\d{2}-\d{2}$')
 where i.delivery_date is null and jsonb_typeof(i.due_dates) = 'object';

-- 2. Bảng lũy kế cho từng bước (item, công đoạn, lần) -------------------------
do $$
declare t text;
begin
  select format_type(a.atttypid, a.atttypmod) into t
    from pg_attribute a where a.attrelid = 'public.items'::regclass and a.attname = 'id';
  execute format('create table if not exists public.item_stage_summary(
      item_id %s not null references public.items(id) on delete cascade,
      stage   text not null,
      visit   int  not null default 1,
      k       int,
      qty     numeric not null default 0,
      primary key (item_id, stage, visit))', t);
end $$;
create index if not exists iss_stage_item_idx on public.item_stage_summary (stage, item_id);

alter table public.item_stage_summary enable row level security;
drop policy if exists "iss read" on public.item_stage_summary;
create policy "iss read" on public.item_stage_summary for select to authenticated using (true);
grant select on public.item_stage_summary to authenticated;      -- chỉ trigger (security definer) mới được ghi

-- 3. Hàm tách steps thành (công đoạn, lần, thứ tự bước) ------------------------
create or replace function public.iss_steps(p_steps jsonb)
returns table(stage text, visit int, k int) language sql immutable as $$
  select t.stage, (row_number() over (partition by t.stage order by t.ord))::int, (t.ord - 1)::int
    from jsonb_array_elements_text(case when jsonb_typeof(p_steps) = 'array' then p_steps else '[]'::jsonb end)
         with ordinality as t(stage, ord)
$$;

-- 4. Nạp số liệu hiện có (đặt, không cộng dồn nên chạy lại vẫn đúng) -------------
insert into public.item_stage_summary (item_id, stage, visit, k)
  select i.id, t.stage, t.visit, t.k from public.items i cross join lateral public.iss_steps(i.steps) t
  on conflict (item_id, stage, visit) do update set k = excluded.k;

insert into public.item_stage_summary (item_id, stage, visit, qty)
  select p.item_id, p.stage, coalesce(p.visit, 1), sum(p.qty) from public.progress p group by 1, 2, 3
  on conflict (item_id, stage, visit) do update set qty = excluded.qty;

-- 5. Trigger: progress INSERT/UPDATE/DELETE tự cộng/trừ lũy kế ------------------
create or replace function public.iss_from_progress() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op in ('UPDATE', 'DELETE') then
    update public.item_stage_summary set qty = qty - old.qty
     where item_id = old.item_id and stage = old.stage and visit = coalesce(old.visit, 1);
  end if;
  if tg_op in ('INSERT', 'UPDATE') then
    insert into public.item_stage_summary (item_id, stage, visit, qty)
    values (new.item_id, new.stage, coalesce(new.visit, 1), new.qty)
    on conflict (item_id, stage, visit) do update set qty = public.item_stage_summary.qty + excluded.qty;
  end if;
  return null;
end $$;
drop trigger if exists trg_iss_progress on public.progress;
create trigger trg_iss_progress after insert or update or delete on public.progress
  for each row execute function public.iss_from_progress();

-- 6. Trigger: items.steps đổi -> dựng lại các dòng bước (giữ lũy kế đã có) -------
create or replace function public.iss_from_items() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if jsonb_typeof(new.steps) = 'array' then
    insert into public.item_stage_summary (item_id, stage, visit, k)
      select new.id, t.stage, t.visit, t.k from public.iss_steps(new.steps) t
      on conflict (item_id, stage, visit) do update set k = excluded.k;
    delete from public.item_stage_summary s
     where s.item_id = new.id and s.qty = 0
       and not exists (select 1 from public.iss_steps(new.steps) t where t.stage = s.stage and t.visit = s.visit);
    update public.item_stage_summary s set k = null
     where s.item_id = new.id and s.k is not null
       and not exists (select 1 from public.iss_steps(new.steps) t where t.stage = s.stage and t.visit = s.visit);
  end if;
  return null;
end $$;
drop trigger if exists trg_iss_items on public.items;
create trigger trg_iss_items after insert or update of steps on public.items
  for each row execute function public.iss_from_items();

-- 7. Xóa công đoạn -> xóa lũy kế của công đoạn đó -------------------------------
create or replace function public.iss_from_stages() returns trigger
language plpgsql security definer set search_path = public as $$
begin delete from public.item_stage_summary where stage = old.name; return null; end $$;
drop trigger if exists trg_iss_stages on public.stages;
create trigger trg_iss_stages after delete on public.stages for each row execute function public.iss_from_stages();

-- 7b. Đổi tên công đoạn -> đổi theo trong bảng lũy kế
create or replace function public.iss_stage_rename() returns trigger
language plpgsql security definer set search_path = public as $$
begin update public.item_stage_summary set stage = new.name where stage = old.name; return null; end $$;
drop trigger if exists trg_iss_stage_rename on public.stages;
create trigger trg_iss_stage_rename after update of name on public.stages
  for each row when (old.name is distinct from new.name) execute function public.iss_stage_rename();

-- 8. View cũ đọc từ bảng lũy kế (nhanh, không SUM trên bảng lịch sử) -------------
drop view if exists public.v_progress_step;
create view public.v_progress_step with (security_invoker = true) as
  select item_id, stage, visit, qty from public.item_stage_summary where qty > 0;
drop view if exists public.v_progress;
create view public.v_progress with (security_invoker = true) as
  select item_id, stage, sum(qty) as qty from public.item_stage_summary where qty > 0 group by item_id, stage;
grant select on public.v_progress_step, public.v_progress to authenticated;


-- ============================================================================
-- PHẦN 10. Chặn lập BBGH vượt phần còn lại, dọn dòng chuyển giao ẩn
-- Nguồn: supabase_patch_sg_v4.sql
-- ============================================================================
-- Vá SG v4: (1) chặn lập BBGH vượt phần còn lại ở MÁY CHỦ, (2) admin dọn các dòng chuyển giao đã bị ẩn.
-- Chạy sau supabase_patch_handover.sql, _handover2.sql, _handover3.sql. An toàn khi chạy lại.

-- Số còn lập được BBGH của một dòng = bbable − phần công đoạn liền sau đã nhận/xác nhận (trừ dần từ lô cũ nhất).
create or replace function public.bb_avail(p_id bigint) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare h public.handover; down numeric; before numeric; own numeric;
begin
  select * into h from public.handover where id = p_id;
  if not found then return 0; end if;
  own := h.bbable;
  if own <= 0 then return 0; end if;
  select coalesce(sum(conf_qty + rcv_qty), 0) into down from public.handover
   where item_id = h.item_id and from_stage = h.to_stage and from_visit = h.to_visit;
  select coalesce(sum(bbable), 0) into before from public.handover
   where item_id = h.item_id and to_stage = h.to_stage and to_visit = h.to_visit and bbable > 0
     and (created_at, id) < (h.created_at, h.id);
  return own - least(own, greatest(0, down - before));
end $$;
grant execute on function public.bb_avail(bigint) to authenticated;

create or replace function public.make_bbgh(p jsonb, hdr jsonb) returns bigint
language plpgsql security definer set search_path = public as $$
declare e jsonb; h public.handover; q numeric; av numeric; tot numeric := 0; n int := 0; rows jsonb := '[]'::jsonb; lid bigint;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  for e in select * from jsonb_array_elements(p) loop
    select * into h from public.handover where id = (e->>'id')::bigint for update;
    if not found then raise exception 'Không tìm thấy dòng chuyển giao #%', e->>'id'; end if;
    if not public.ho_can(h.to_stage) then raise exception 'Bạn không thuộc công đoạn % nên không lập BBGH được', h.to_stage; end if;
    q := (e->>'qty')::numeric;
    if q is null or q <= 0 then raise exception 'Số lượng BBGH phải lớn hơn 0'; end if;
    av := public.bb_avail(h.id);
    if q > av then raise exception 'Số lượng BBGH (%) vượt số còn lập được (%) của dòng #% (đã trừ phần công đoạn kế tiếp đã nhận)', q, av, h.id; end if;
    update public.handover set bb_qty = bb_qty + q, last_by = auth.uid(), last_at = now(),
      log = log || jsonb_build_array(jsonb_build_object('t', now(), 'by', auth.uid(), 'a', 'bbgh', 'q', q, 'no', hdr->>'no')) where id = h.id;
    rows := rows || jsonb_build_array(jsonb_build_object('id', h.id, 'item_id', h.item_id, 'qty', q, 'lsx', e->>'lsx', 'code', e->>'code'));
    tot := tot + q; n := n + 1;
  end loop;
  insert into public.bbgh_log (no, bb_date, rcv_name, n, total, rows)
  values (coalesce(hdr->>'no', ''), nullif(hdr->>'date', '')::date, hdr->>'rcv', n, tot, rows) returning id into lid;
  return lid;
end $$;

-- Dọn các dòng chuyển giao đã bị ẩn vì chi tiết đã đủ SL/ĐH ở công đoạn nhận (chỉ admin).
-- p_apply=false: chỉ đếm; true: thực hiện. Không đụng tới phần đã xác nhận (conf_qty), đã trả (ret_qty), đã lập BBGH (bb_qty).
--  · phần đang chờ (pend) bị đóng: giảm qty tương ứng
--  · phần đã nhận chưa báo (rcv_qty): bỏ nếu dòng chưa lập BBGH
create or replace function public.purge_hidden_handover(p_apply boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare h public.handover; cum numeric; req numeric; np int := 0; qp numeric := 0; nr int := 0; qr numeric := 0; newq numeric; dp numeric; dr numeric;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if not public.is_admin() then raise exception 'Chỉ quản trị viên được dọn'; end if;
  for h in select * from public.handover where pend > 0 or rcv_qty > 0 order by id for update loop
    select qty_required into req from public.items where id = h.item_id;
    if req is null then continue; end if;
    select coalesce(sum(qty), 0) into cum from public.progress where item_id = h.item_id and stage = h.to_stage and visit = h.to_visit;
    if cum < req then continue; end if;
    dp := h.pend; dr := case when h.bb_qty = 0 then h.rcv_qty else 0 end;
    if dp <= 0 and dr <= 0 then continue; end if;
    if dp > 0 then np := np + 1; qp := qp + dp; end if;
    if dr > 0 then nr := nr + 1; qr := qr + dr; end if;
    if p_apply then
      newq := h.qty - dp - dr;
      if newq <= 0 then delete from public.handover where id = h.id;
      else update public.handover set qty = newq, rcv_qty = rcv_qty - dr, last_by = auth.uid(), last_at = now(),
        log = log || jsonb_build_array(jsonb_build_object('t', now(), 'by', auth.uid(), 'a', 'purge', 'pend', dp, 'rcv', dr)) where id = h.id;
      end if;
    end if;
  end loop;
  return jsonb_build_object('pend_rows', np, 'pend_qty', qp, 'rcv_rows', nr, 'rcv_qty', qr, 'applied', p_apply);
end $$;
grant execute on function public.purge_hidden_handover(boolean) to authenticated;

-- ============================================================================
-- PHẦN 11. Lưu LSX hoàn thành vào Lịch sử rồi tự xóa (thay thế v5)
-- Nguồn: supabase_patch_sg_v6.sql
-- ============================================================================
-- Vá SG v6 (thay thế v5, chạy được dù đã chạy v5 hay chưa): lưu LSX hoàn thành vào Lịch sử rồi TỰ XÓA khỏi các tag khác.
-- Thêm tham số p_force (chỉ admin): bỏ qua điều kiện "còn BBGH chưa lập" để dọn các LSX đã giao xong mà không cần lập BBGH.
-- Kết quả có thêm 'blocked' = các LSX đã đủ SL nhưng còn BBGH chưa lập (đang bị giữ lại).
-- Chạy sau supabase_patch_sg_server.sql và supabase_patch_sg_v4.sql. An toàn khi chạy lại.
--
-- Một LSX được lưu + xóa khi: MỌI chi tiết đủ SL/ĐH ở MỌI bước của quy trình riêng của chi tiết đó (items.steps), và
--  · không còn dòng chuyển giao tới Giao hàng/Kho mà BBGH chưa lập hết (tránh mất cơ hội lập BBGH);
--  · LSX chưa có trong Lịch sử (trùng tên LSX thì giữ nguyên, không xóa).
drop function if exists public.archive_lsx(text, boolean);
create or replace function public.archive_lsx(p_lsx text default null, p_apply boolean default true, p_force boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare l text; names text[] := '{}'; blocked text[] := '{}'; nitems int := 0; skipped int := 0; cnt int;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if p_lsx is null and not public.is_admin() then raise exception 'Chỉ quản trị viên được lưu hàng loạt'; end if;
  if p_force and not public.is_admin() then raise exception 'Chỉ quản trị viên được bỏ qua BBGH'; end if;
  for l in
    select x.lsx from (select distinct lsx from public.items where p_lsx is null or lsx = p_lsx) x
    where not exists (                                   -- còn chi tiết chưa xong
      select 1 from public.items i
       where i.lsx = x.lsx and (
             jsonb_typeof(i.steps) <> 'array' or jsonb_array_length(i.steps) = 0
          or exists (select 1 from public.iss_steps(i.steps) st
                      where coalesce((select sum(p.qty) from public.progress p
                                       where p.item_id = i.id and p.stage = st.stage and p.visit = st.visit), 0) < i.qty_required)))
  loop
    if not p_force and exists (                          -- còn BBGH chưa lập
      select 1 from public.handover h join public.items i on i.id = h.item_id
       where i.lsx = l and h.bbable > 0
         and (h.to_stage ~* 'giao h[aà]ng' or lower(h.to_stage) ~ '(^|[^[:alpha:]])kho([^[:alpha:]]|$)')
         and public.bb_avail(h.id) > 0) then blocked := blocked || l; continue; end if;
    if exists (select 1 from public.lsx_history where lsx = l) then skipped := skipped + 1; continue; end if;
    names := names || l;
    if p_apply then
      insert into public.lsx_history(lsx, total_items, total_qty, started_at, completed_at, payload, archived_by)
      select i.lsx, count(*)::int, sum(i.qty_required),
             (select min(p.created_at) from public.progress p join public.items x on x.id = p.item_id where x.lsx = l),
             coalesce((select max(p.created_at) from public.progress p join public.items x on x.id = p.item_id where x.lsx = l), now()),
             jsonb_agg(jsonb_build_object(
               'po', i.po, 'receiver', i.receiver, 'item_no', i.item_no, 'part_code', i.part_code, 'part_name', i.part_name,
               'qty', i.qty_required, 'steps', i.steps, 'due_dates', i.due_dates,
               'material', i.material, 'dim_l', i.dim_l, 'dim_w', i.dim_w, 'dim_t', i.dim_t, 'shape', i.shape, 'dn', i.dn, 'dt', i.dt,
               'cum', (select coalesce(jsonb_object_agg(z.stage, z.q), '{}'::jsonb)
                         from (select stage, sum(qty) as q from public.progress where item_id = i.id group by stage) z)
             ) order by i.po, i.item_no, i.part_code),
             auth.uid()
        from public.items i where i.lsx = l group by i.lsx
      on conflict (lsx) do nothing;
      delete from public.items where lsx = l;            -- progress, handover, item_stage_summary xóa theo (on delete cascade)
      get diagnostics cnt = row_count; nitems := nitems + cnt;
    end if;
  end loop;
  return jsonb_build_object('n', coalesce(array_length(names, 1), 0), 'items', nitems, 'skipped', skipped, 'blocked', to_jsonb(blocked), 'forced', p_force, 'lsx', to_jsonb(names), 'applied', p_apply);
end $$;
grant execute on function public.archive_lsx(text, boolean, boolean) to authenticated;

-- ============================================================================
-- PHẦN 12. Cấp quyền bảng cho tài khoản đăng nhập
-- Nguồn: supabase_patch_sg_grants.sql
-- ============================================================================
-- Cấp lại quyền bảng cho tài khoản đăng nhập (authenticated). Việc ghi/đọc vẫn bị giới hạn bởi RLS (chính sách theo quyền import/xóa/admin).
-- Dùng khi gặp lỗi "permission denied for table items" lúc import. An toàn khi chạy lại.
grant usage on schema public to authenticated;
grant select, insert, update, delete on public.items, public.progress, public.handover, public.stages, public.processes, public.profiles,
      public.app_settings, public.lsx_history to authenticated;
grant select on public.item_stage_summary to authenticated;
grant select on public.v_progress, public.v_progress_step to authenticated;
do $$ begin
  if to_regclass('public.bbgh_log') is not null then execute 'grant select, insert, update, delete on public.bbgh_log to authenticated'; end if;
  if to_regclass('public.items_id_seq') is not null then execute 'grant usage, select on all sequences in schema public to authenticated'; end if;
end $$;

-- ============================================================================
-- PHẦN 13. Tên đơn hàng và ghi chú kỹ thuật
-- Nguồn: supabase_patch_order_name.sql
-- ============================================================================
-- Thêm cột "Tên đơn hàng" cho bảng items (hiển thị ở tag Tổng quan)
alter table public.items add column if not exists order_name text default '';

-- Ghi chú kỹ thuật cho từng chi tiết (hiện ở tab Lệnh & In QR, in lên nhãn tùy chọn)
alter table public.items add column if not exists tech_note text default '';

-- ============================================================================
-- PHẦN 14. Trigger tự tạo lô chờ xác nhận
-- Nguồn: supabase_patch_handover_trigger.sql
-- ============================================================================
-- Vá: SERVER tự tạo lô "chờ xác nhận" ngay khi tiến độ được ghi (trigger).
-- Dù máy trạm / máy quét lỗi sau khi lưu tiến độ, lô cho công đoạn kế tiếp vẫn được tạo.
-- Chạy SAU supabase_patch_handover.sql, supabase_patch_handover2.sql (và steps). An toàn khi chạy lại.
--
-- Quy tắc:
--  * Chỉ áp dụng cho tiến độ DƯƠNG ghi trực tiếp (quét/báo tiến độ). Tiến độ do chính hàm
--    confirm_handovers / report_received ghi (xác nhận) tự lo lô kế tiếp -> trigger bỏ qua, không tạo trùng.
--  * Công đoạn kế tiếp lấy từ items.steps (lọc công đoạn còn tồn tại, đánh số lần đi qua giống app).
--    Mặt hàng chưa có items.steps: trigger không làm gì (app vẫn tự tạo như cũ).
--  * Chống trùng bằng chỉ mục duy nhất handover(from_pid); app gửi lại cũng không tạo thêm.

-- 1) Mỗi dòng tiến độ chỉ sinh tối đa 1 dòng chuyển giao (NULL được phép nhiều lần)
create unique index if not exists handover_from_pid_uq on public.handover (from_pid);

-- 2) Hàm trigger (mức câu lệnh: cả lô quét lưu chung một batch_id)
create or replace function public.progress_make_handover() returns trigger
language plpgsql security definer set search_path = public as $$
declare b uuid := gen_random_uuid();
begin
  if coalesce(current_setting('app.ho_skip', true), '') = '1' then return null; end if;
  insert into public.handover (batch_id, item_id, from_stage, from_visit, to_stage, to_visit, qty, from_pid)
  select b, n.item_id, n.stage, n.visit, nx.s, nx.v, n.qty, n.id
  from new_rows n
  join public.items it on it.id = n.item_id
  cross join lateral (
    with st as (
      select e.value #>> '{}' as s, e.ord
      from jsonb_array_elements(case when jsonb_typeof(it.steps) = 'array' then it.steps else '[]'::jsonb end)
           with ordinality as e(value, ord)
      where exists (select 1 from public.stages g where g.name = e.value #>> '{}')
    ), nb as (
      select s, row_number() over (order by ord) as k,
             row_number() over (partition by s order by ord) as v
      from st
    )
    select t.s, t.v from nb c join nb t on t.k = c.k + 1
    where c.s = n.stage and c.v = n.visit
  ) nx
  where n.qty > 0
  on conflict (from_pid) do nothing;
  return null;
end $$;

drop trigger if exists progress_make_handover on public.progress;
create trigger progress_make_handover after insert on public.progress
  referencing new table as new_rows
  for each statement execute function public.progress_make_handover();

-- 3) Hàm xác nhận / báo tiến độ phần đã nhận: giữ nguyên logic, chỉ thêm cờ bỏ qua trigger
create or replace function public.confirm_handovers(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare e jsonb; h public.handover; q numeric; pid bigint; req numeric; cur numeric; n int := 0; b uuid := gen_random_uuid();
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  perform set_config('app.ho_skip', '1', true);
  for e in select * from jsonb_array_elements(p) loop
    select * into h from public.handover where id = (e->>'id')::bigint for update;
    if not found then raise exception 'Không tìm thấy dòng chuyển giao #%', e->>'id'; end if;
    if not public.ho_can(h.to_stage) then raise exception 'Bạn không thuộc công đoạn % nên không xác nhận được', h.to_stage; end if;
    q := (e->>'qty')::numeric;
    if q is null or q <= 0 then raise exception 'Số lượng xác nhận phải lớn hơn 0'; end if;
    if q > h.pend then raise exception 'Số lượng xác nhận (%) vượt số đang chờ (%) của dòng #%', q, h.pend, h.id; end if;
    select qty_required into req from public.items where id = h.item_id;
    select coalesce(sum(qty), 0) into cur from public.progress where item_id = h.item_id and stage = h.to_stage and visit = h.to_visit;
    if cur + q > req then raise exception 'Vượt SL/ĐH tại công đoạn %: đã % + % > %', h.to_stage, cur, q, req; end if;
    insert into public.progress (item_id, stage, qty, visit) values (h.item_id, h.to_stage, q, h.to_visit) returning id into pid;
    update public.handover set conf_qty = conf_qty + q, last_by = auth.uid(), last_at = now(),
      log = log || jsonb_build_array(jsonb_build_object('t', now(), 'by', auth.uid(), 'a', 'confirm', 'q', q))
      where id = h.id;
    if nullif(e->>'ns', '') is not null then
      insert into public.handover (batch_id, item_id, from_stage, from_visit, to_stage, to_visit, qty, from_pid)
      values (b, h.item_id, h.to_stage, h.to_visit, e->>'ns', coalesce((e->>'nv')::int, 1), q, pid);
    end if;
    n := n + 1;
  end loop;
  return jsonb_build_object('n', n);
end $$;

create or replace function public.report_received(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare e jsonb; h public.handover; q numeric; pid bigint; req numeric; cur numeric; n int := 0; b uuid := gen_random_uuid();
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  perform set_config('app.ho_skip', '1', true);
  for e in select * from jsonb_array_elements(p) loop
    select * into h from public.handover where id = (e->>'id')::bigint for update;
    if not found then raise exception 'Không tìm thấy dòng chuyển giao #%', e->>'id'; end if;
    if not public.ho_can(h.to_stage) then raise exception 'Bạn không thuộc công đoạn % nên không báo tiến độ được', h.to_stage; end if;
    q := (e->>'qty')::numeric;
    if q is null or q <= 0 then raise exception 'Số lượng phải lớn hơn 0'; end if;
    if q > h.rcv_qty then raise exception 'Số lượng (%) vượt số đã nhận chưa báo (%) của dòng #%', q, h.rcv_qty, h.id; end if;
    select qty_required into req from public.items where id = h.item_id;
    select coalesce(sum(qty), 0) into cur from public.progress where item_id = h.item_id and stage = h.to_stage and visit = h.to_visit;
    if cur + q > req then raise exception 'Vượt SL/ĐH tại công đoạn %: đã % + % > %', h.to_stage, cur, q, req; end if;
    insert into public.progress (item_id, stage, qty, visit) values (h.item_id, h.to_stage, q, h.to_visit) returning id into pid;
    update public.handover set rcv_qty = rcv_qty - q, conf_qty = conf_qty + q, last_by = auth.uid(), last_at = now(),
      log = log || jsonb_build_array(jsonb_build_object('t', now(), 'by', auth.uid(), 'a', 'report', 'q', q)) where id = h.id;
    if nullif(e->>'ns', '') is not null then
      insert into public.handover (batch_id, item_id, from_stage, from_visit, to_stage, to_visit, qty, from_pid)
      values (b, h.item_id, h.to_stage, h.to_visit, e->>'ns', coalesce((e->>'nv')::int, 1), q, pid);
    end if;
    n := n + 1;
  end loop;
  return jsonb_build_object('n', n);
end $$;

grant execute on function public.confirm_handovers(jsonb), public.report_received(jsonb) to authenticated;


-- ============================================================================
-- PHẦN 15. Tối ưu truy vấn + sửa phạm vi công đoạn theo nhóm, lưu Lịch sử theo steps
-- Nguồn: supabase_patch_sg_v7.sql
-- ============================================================================
-- Vá SG v7 (03/12/2026): tối ưu truy vấn + sửa 4 điểm lệch giữa máy chủ và ứng dụng
-- 1) my_stages(): phạm vi công đoạn của tài khoản, GỒM cả nhóm công đoạn (perms.groups)
--    -> ho_can() dùng hàm này: nhân viên được cấp công đoạn qua nhóm xác nhận / trả lại / lập BBGH được.
-- 2) Chặn ghi tiến độ công đoạn không thuộc phạm vi (RLS progress), giống giới hạn trên giao diện.
-- 3) archive_completed_lsx(): tính "hoàn thành" theo items.steps (giống archive_lsx v6),
--    để LSX hoàn thành luôn được lưu Lịch sử trước khi bị xóa ở tag Lệnh & In QR.
-- 4) Đồng bộ tiết kiệm: items.updated_at, item_stage_summary.updated_at, bảng sync_deleted (dòng đã xóa),
--    bộ đếm phiên bản theo bảng (sequence, không khóa dòng) và RPC sync_state(): 1 truy vấn thay cho 13.
--    Ứng dụng giữ dữ liệu trên máy (IndexedDB) và chỉ tải phần thay đổi.
-- 5) history_mine(): nhân viên chỉ tải chi tiết lịch sử thuộc công đoạn của mình.
-- Ứng dụng vẫn chạy bình thường khi CHƯA chạy bản vá này (tự quay về cách tải cũ).
-- ---------------------------------------------------------------------------
-- 1. Phạm vi công đoạn của tài khoản đang đăng nhập (admin = mọi công đoạn)
--    Nhóm công đoạn lưu ở app_settings('stage_groups'): smap = {công đoạn: id nhóm}, sub = [{id,...}]
--    Quyền theo nhóm lưu ở profiles.perms.groups = {id nhóm: {tabs, acts}}
-- ---------------------------------------------------------------------------
create or replace function public.my_stages() returns text[]
language sql stable security definer set search_path = public as $$
  select case
    when p.role = 'admin' then (select coalesce(array_agg(s.name order by s.seq), '{}') from public.stages s)
    else (
      select coalesce(array_agg(distinct z.x), '{}')
      from (
        select p.stage as x
        union all select unnest(coalesce(p.stages, '{}'))
        union all
        select m.key
          from public.app_settings a
          cross join lateral jsonb_each_text(case when jsonb_typeof(a.value -> 'smap') = 'object' then a.value -> 'smap' else '{}'::jsonb end) m
         where a.key = 'stage_groups'
           and jsonb_typeof(p.perms -> 'groups') = 'object'
           and (p.perms -> 'groups') ? m.value
           and exists (select 1 from jsonb_array_elements(case when jsonb_typeof(a.value -> 'sub') = 'array' then a.value -> 'sub' else '[]'::jsonb end) g
                        where g ->> 'id' = m.value)
      ) z
      where z.x is not null and exists (select 1 from public.stages s where s.name = z.x))
  end
  from public.profiles p
  where p.id = auth.uid() and not p.locked
$$;

create or replace function public.ho_can(p_stage text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_admin() or p_stage = any(coalesce(public.my_stages(), '{}'))
$$;
grant execute on function public.my_stages(), public.ho_can(text) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Ghi tiến độ: chỉ công đoạn trong phạm vi của mình (admin: mọi công đoạn).
--    Các hàm xác nhận / trả lại chạy quyền máy chủ (security definer) nên không bị ảnh hưởng.
-- ---------------------------------------------------------------------------
drop policy if exists "insert own progress" on public.progress;
create policy "insert own progress" on public.progress for insert to authenticated
  with check (user_id = auth.uid() and public.ho_can(stage));

-- ---------------------------------------------------------------------------
-- 3. Lưu Lịch sử LSX hoàn thành, tính theo items.steps (không xóa; ứng dụng tự xóa sau khi lưu)
-- ---------------------------------------------------------------------------
create or replace function public.archive_completed_lsx(p_lsx text default null) returns integer
language plpgsql security definer set search_path = public as $$
declare n int := 0;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  if p_lsx is null and not public.is_admin() then raise exception 'Chỉ quản trị viên được lưu hàng loạt'; end if;
  insert into public.lsx_history(lsx, total_items, total_qty, started_at, completed_at, payload, archived_by)
  select i.lsx, count(*)::int, sum(i.qty_required),
         (select min(p.created_at) from public.progress p join public.items x on x.id = p.item_id where x.lsx = i.lsx),
         coalesce((select max(p.created_at) from public.progress p join public.items x on x.id = p.item_id where x.lsx = i.lsx), now()),
         jsonb_agg(jsonb_build_object(
           'po', i.po, 'receiver', i.receiver, 'item_no', i.item_no, 'part_code', i.part_code, 'part_name', i.part_name,
           'qty', i.qty_required, 'steps', i.steps, 'due_dates', i.due_dates,
           'material', i.material, 'dim_l', i.dim_l, 'dim_w', i.dim_w, 'dim_t', i.dim_t, 'shape', i.shape, 'dn', i.dn, 'dt', i.dt,
           'cum', (select coalesce(jsonb_object_agg(z.stage, z.q), '{}'::jsonb)
                     from (select stage, sum(qty) as q from public.progress where item_id = i.id group by stage) z)
         ) order by i.po, i.item_no, i.part_code),
         auth.uid()
    from public.items i
   where (p_lsx is null or i.lsx = p_lsx)
     and not exists (                                  -- mọi chi tiết của LSX đủ SL/ĐH ở mọi bước
       select 1 from public.items j
        where j.lsx = i.lsx and (
              jsonb_typeof(j.steps) is distinct from 'array' or jsonb_array_length(j.steps) = 0
           or exists (select 1 from public.iss_steps(j.steps) st
                       where coalesce((select sum(p.qty) from public.progress p
                                        where p.item_id = j.id and p.stage = st.stage and p.visit = st.visit), 0) < j.qty_required)))
   group by i.lsx
  on conflict (lsx) do nothing;
  get diagnostics n = row_count;
  return n;
end $$;
grant execute on function public.archive_completed_lsx(text) to authenticated;

-- ---------------------------------------------------------------------------
-- 4a. Dấu thời gian sửa đổi (để tải phần thay đổi)
-- ---------------------------------------------------------------------------
create or replace function public.touch_updated_at() returns trigger
language plpgsql as $$ begin new.updated_at := now(); return new; end $$;

alter table public.items add column if not exists updated_at timestamptz not null default now();
create index if not exists items_updated_at_idx on public.items (updated_at);
drop trigger if exists trg_items_touch on public.items;
create trigger trg_items_touch before update on public.items
  for each row execute function public.touch_updated_at();

alter table public.item_stage_summary add column if not exists updated_at timestamptz not null default now();
create index if not exists iss_updated_at_idx on public.item_stage_summary (updated_at);
drop trigger if exists trg_iss_touch on public.item_stage_summary;
create trigger trg_iss_touch before update on public.item_stage_summary
  for each row execute function public.touch_updated_at();

-- 4b. Dòng đã xóa (để máy trạm bỏ khỏi bộ nhớ đệm). Tự dọn bản ghi cũ hơn 40 ngày.
create table if not exists public.sync_deleted (
  tbl text not null,
  id  text not null,
  at  timestamptz not null default now()
);
create index if not exists sync_deleted_tbl_at_idx on public.sync_deleted (tbl, at);
alter table public.sync_deleted enable row level security;
drop policy if exists "sync_deleted read" on public.sync_deleted;
create policy "sync_deleted read" on public.sync_deleted for select to authenticated using (true);
grant select on public.sync_deleted to authenticated;

create or replace function public.sync_tomb() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.sync_deleted (tbl, id) select tg_table_name, o.id::text from old_rows o;
  delete from public.sync_deleted where tbl = tg_table_name and at < now() - interval '40 days';
  return null;
end $$;
drop trigger if exists trg_items_tomb on public.items;
create trigger trg_items_tomb after delete on public.items
  referencing old table as old_rows for each statement execute function public.sync_tomb();

-- 4c. Bộ đếm phiên bản theo bảng: dùng sequence nên không khóa dòng, không gây chờ/deadlock khi nhiều máy cùng lưu
create or replace function public.sync_bump() returns trigger
language plpgsql security definer set search_path = public as $$
begin perform nextval(format('public.%I', 'sync_seq_' || tg_table_name)::regclass); return null; end $$;

do $$ declare t text; begin
  foreach t in array array['items','progress','handover','stages','processes','app_settings','profiles','lsx_history'] loop
    execute format('create sequence if not exists public.%I', 'sync_seq_' || t);
    execute format('drop trigger if exists trg_sync_ver on public.%I', t);
    execute format('create trigger trg_sync_ver after insert or update or delete on public.%I for each statement execute function public.sync_bump()', t);
  end loop;
end $$;

-- 4d. Một truy vấn cho biết bảng nào đã đổi + giờ máy chủ + hồ sơ của mình + máy chủ có trigger tạo lô hay không
create or replace function public.sync_state() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v jsonb := '{}'::jsonb; t text; n bigint;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  foreach t in array array['items','progress','handover','stages','processes','app_settings','profiles','lsx_history'] loop
    execute format('select case when is_called then last_value else 0 end from public.%I', 'sync_seq_' || t) into n;
    v := v || jsonb_build_object(t, n);
  end loop;
  return jsonb_build_object(
    'v', 7,
    'now', now(),
    'ver', v,
    'me', (select jsonb_build_object('role', p.role, 'stage', p.stage, 'stages', p.stages, 'perms', p.perms, 'locked', p.locked)
             from public.profiles p where p.id = auth.uid()),
    'ho_trigger', exists (select 1 from pg_trigger where tgname = 'progress_make_handover' and not tgisinternal));
end $$;
grant execute on function public.sync_state() to authenticated;

-- ---------------------------------------------------------------------------
-- 5. Lịch sử cho nhân viên: chỉ trả các chi tiết thuộc công đoạn của mình (giảm dung lượng tải)
--    Điều kiện rộng hơn hoặc bằng bộ lọc trên ứng dụng (ứng dụng lọc lại lần nữa).
-- ---------------------------------------------------------------------------
create or replace function public.history_mine()
returns table (id uuid, lsx text, total_items int, total_qty numeric, started_at timestamptz, completed_at timestamptz, payload jsonb)
language sql stable security definer set search_path = public as $$
  with sc as (select coalesce(public.my_stages(), '{}') as s)
  select h.id, h.lsx, h.total_items, h.total_qty, h.started_at, h.completed_at,
         coalesce((select jsonb_agg(e.value order by e.ord)
                     from jsonb_array_elements(case when jsonb_typeof(h.payload) = 'array' then h.payload else '[]'::jsonb end) with ordinality e(value, ord)
                    where case
                      when jsonb_typeof(e.value -> 'steps') = 'array' and jsonb_array_length(e.value -> 'steps') > 0
                        then exists (select 1 from jsonb_array_elements_text(e.value -> 'steps') x where x = any(sc.s))
                      when jsonb_typeof(e.value -> 'due_dates') = 'object' and e.value -> 'due_dates' <> '{}'::jsonb
                        then (e.value -> 'due_dates') ?| sc.s
                      else jsonb_typeof(e.value -> 'cum') = 'object' and (e.value -> 'cum') ?| sc.s
                    end), '[]'::jsonb)
    from public.lsx_history h, sc
   where auth.uid() is not null
   order by h.completed_at desc, h.id
$$;
grant execute on function public.history_mine() to authenticated;

-- KIỂM TRA SAU KHI CHẠY (tùy chọn): báo tiến độ 1 dòng ở công đoạn có bước kế tiếp rồi chạy
--   select * from public.handover order by id desc limit 5;   -- phải thấy lô mới, from_pid = id dòng tiến độ
--   select public.sync_state();   -- (đăng nhập bằng tài khoản app) phải trả {"v":7, ...}

commit;
notify pgrst, 'reload schema';
