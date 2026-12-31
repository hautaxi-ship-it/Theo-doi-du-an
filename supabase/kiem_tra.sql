-- kiem_tra.sql · CHỈ ĐỌC. Chạy sau khi nâng cấp: mọi dòng phải là OK.
with c(muc, ok) as (
  select 'Bản vá ' || v, exists (select 1 from public.app_migrations m where m.version = v)
    from unnest(array['0000','0001','0002','0003','0004','0005','0006','0007','0008','0009','0010','0011','0012','0013','0014','0015','0016','0017','0018','0019','0020','0021','0022','0023','0024','0025','0026','0027','0028','0029','0030','0032','0033','0034','0035','0036','0037','0038','0039', '0040', '0041', '0042', '0043','0044','0045','0046','0047','0048','0049','0050','0051','0052','0053','0054','0055','0056','0057', '0058', '0059', '0060', '0061','0062','0063','0064', '0065', '0066', '0067', '0068', '0069']) v
  union all select 'Ghi đạt bản cũ (qc_lot_ok_item)', to_regprocedure('public.qc_lot_ok_item(uuid, text, text)') is not null
  union all select 'Import theo BOM (import_bom)', to_regprocedure('public.import_bom(jsonb, text)') is not null
  union all select 'Ghi đạt (qc_item_ok)', to_regprocedure('public.qc_item_ok(uuid, text, integer, text)') is not null
  union all select 'Cột items.' || x, exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'items' and column_name = x)
    from unnest(array['mat_desc','kl_dh']) x
  union all select 'In công nghệ máy có Mô tả kỹ thuật vật tư', coalesce(strpos((select prosrc from pg_proc where oid = to_regprocedure('public.cn_items(text[], text[])')), 'mat_desc') > 0, false)
  union all select 'Tab Nesting', to_regprocedure('public.nest_page(jsonb, text, int)') is not null and to_regprocedure('public.nest_opts(text, text, text[], int, text)') is not null
  union all select 'Phiếu lỗi QC: Chi phí (vnđ)', exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'qc_ticket' and column_name = 'cost') and to_regprocedure('public.qc_resolve(bigint, text, text, numeric)') is not null
  union all select 'Nesting: nhãn Mới (nest_imp)', to_regprocedure('public.nest_imp(text[])') is not null
  union all select 'Nesting: Thống kê LSX, Xuất Excel', to_regprocedure('public.nest_stat(jsonb, text, int)') is not null and to_regprocedure('public.nest_xrows(text[], text[], text, int)') is not null
  union all select 'import_items nhận KL/ĐH', coalesce(strpos((select prosrc from pg_proc where oid = to_regprocedure('public.import_items(jsonb, text)')), 'kl_dh') > 0, false)
  union all select 'Danh sách trả về KL/ĐH', coalesce(strpos((select prosrc from pg_proc where oid = to_regprocedure('public.v81_ct(public.items)')), 'kl_dh') > 0, false)
  union all select 'Hạng mục LSX (nếu THIẾU: khai báo ở app, Danh mục sản xuất › Hạng mục LSX)', exists (select 1 from public.app_settings where key = 'lsx_cats' and jsonb_typeof(value -> 'list') = 'array' and value -> 'list' <> '[]'::jsonb)
  union all select 'Báo hủy chi tiết LSX (hủy, khôi phục, nhật ký)', to_regclass('public.item_cancel_log') is not null and to_regprocedure('public.item_cancel(uuid[], text[], text, boolean)') is not null
      and to_regprocedure('public.item_restore(uuid[], text)') is not null
      and to_regprocedure('public.cancel_get(uuid)') is not null and to_regprocedure('public.cancel_lsx(text)') is not null and to_regprocedure('public.lsx_mine(text)') is not null and to_regprocedure('public.data_page_off(jsonb, text, int)') is not null
  union all select 'Số 0018 đúng bản bao_huy', exists (select 1 from public.app_migrations m where m.version = '0018' and m.name = 'bao_huy')
  union all select 'Số 0019 đúng bản cong_doan_lsx', exists (select 1 from public.app_migrations m where m.version = '0019' and m.name = 'cong_doan_lsx')
  union all select 'Số 0020 đúng bản phan_quyen_nesting', exists (select 1 from public.app_migrations m where m.version = '0020' and m.name = 'phan_quyen_nesting')
  union all select 'Số 0021 đúng bản tong_quan_nhieu_cong_doan', exists (select 1 from public.app_migrations m where m.version = '0021' and m.name = 'tong_quan_nhieu_cong_doan')
  union all select 'Số 0022 đúng bản kiem_tra_bom', exists (select 1 from public.app_migrations m where m.version = '0022' and m.name = 'kiem_tra_bom')
  union all select 'Số 0023 đúng bản sl_sp_le', exists (select 1 from public.app_migrations m where m.version = '0023' and m.name = 'sl_sp_le')
  union all select 'SL/SP nhận số lẻ 2 chữ số', exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'items' and column_name = 'qty_per_product' and data_type = 'numeric')
      and coalesce(strpos((select prosrc from pg_proc where oid = to_regprocedure('public.import_items(jsonb, text)')), 'numeric, 2) <= 0') > 0, false)
  union all select 'Phân quyền: chức vụ Kỹ thuật công nghệ, quyền Kiểm tra BOM', exists (select 1 from public.role_rights where cv = 'cn' and name = 'Kỹ thuật công nghệ')
      and exists (select 1 from public.perm_codes() where code = 'bom.x') and (select count(*) from public.role_rights where cv in ('qt','kh','kt','cn') and 'bom.x' = any(r)) = 4
  union all select 'Tổng quan chọn nhiều công đoạn', to_regprocedure('public.ovw_page(text, text, text, int, text, text[])') is not null and to_regprocedure('public.ovw_page(text, text, text, int, text)') is null
      and to_regprocedure('public.ovw_sel(text, text[])') is not null
  union all select 'Bước trước tự xong theo bước sau', to_regprocedure('public.ecum_steps(uuid, jsonb)') is not null
      and strpos((select prosrc from pg_proc where oid = to_regprocedure('public.isum_refresh(uuid[])')), 'unbounded preceding') > 0
      and strpos((select prosrc from pg_proc where oid = to_regprocedure('public.lsx_summary_refresh(text[])')), 'unbounded preceding') > 0
      and strpos((select prosrc from pg_proc where oid = to_regprocedure('public.resolve_scan(text, text)')), 'ecum_steps') > 0
  union all select 'Cụm BOM nhiều cấp: cụm cha, cấp, con tự xong theo cụm', exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'items' and column_name = 'parent_id')
      and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'items' and column_name = 'lvl')
      and to_regprocedure('public.ecum_pf(uuid)') is not null and to_regprocedure('public.ino_nat(text, smallint)') is not null
      and strpos((select prosrc from pg_proc where oid = to_regprocedure('public.ecum_steps(uuid, jsonb)')), 'ecum_pf') > 0
      and strpos((select prosrc from pg_proc where oid = to_regprocedure('public.isum_refresh(uuid[])')), 'ecum_pf') > 0
      and strpos((select prosrc from pg_proc where oid = to_regprocedure('public.lsx_summary_refresh(text[])')), 'ecum_pf') > 0
      and strpos((select prosrc from pg_proc where oid = to_regprocedure('public.import_bom(jsonb, text)')), 'parent_id') > 0
  union all select 'Báo cáo tiến độ lọc cột theo Bước', to_regprocedure('public.rep_step_opts(jsonb, text)') is not null
      and strpos((select prosrc from pg_proc where oid = to_regprocedure('public.v81_cols_ok(public.item_sum, jsonb, date)')), 'generate_subscripts') > 0
  union all select 'Phân quyền: đủ 6 chức vụ', to_regclass('public.role_rights') is not null and (select count(*) from public.role_rights where cv in ('qt','ql','kh','kt','cl','nv')) = 6
  union all select 'Phân quyền: lưu theo chức vụ, theo người, nhập Excel', to_regprocedure('public.perm_role_save(text, text[])') is not null and to_regprocedure('public.perm_save(uuid, jsonb)') is not null and to_regprocedure('public.perm_import(jsonb, jsonb, boolean)') is not null
  union all select 'Phân quyền: máy chủ chặn ở ' || x, coalesce(strpos((select prosrc from pg_proc where oid = to_regprocedure('public.' || x)), 'perm_need(') > 0, false)
    from unnest(array['import_items(jsonb, text)','import_bom(jsonb, text)','items_delete(uuid[], boolean)','item_cancel(uuid[], text[], text, boolean)','save_scans(jsonb, text)','make_bbgh(jsonb, jsonb)','qc_create(jsonb)','qc_resolve(bigint, text, text, numeric)','rep_page(jsonb, text, integer)','rep_step_opts(jsonb, text)','syn_lsx(text, text, text, integer)','prog_imp_check(text, jsonb)','prog_tpl(text, text[], integer)']) x
  union all select 'Danh mục sản xuất, Danh mục chất lượng: kiểm quyền và nhật ký', to_regclass('public.cfg_log') is not null and to_regprocedure('public.cfg_log_page(text, bigint, int)') is not null and to_regprocedure('public.stage_use(text)') is not null
      and (select count(*) from pg_policies where schemaname = 'public' and policyname in ('cat insert settings','cat update settings','cat insert stages','cat update stages','cat delete stages')) = 5
  union all select 'Nesting chia theo mã hạng mục (nest_cats)', to_regprocedure('public.nest_cats(text, text)') is not null and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'lsx_summary' and column_name = 'cat')
  union all select 'Nesting: số cộng sẵn lsx_stage khớp chi tiết', not exists (
      select 1 from (select x.lsx, u.s, count(*)::int as n, coalesce(sum(i.qty_required), 0) as q, coalesce(sum(i.kl_dh), 0) as k
                       from public.item_sum x join public.items i on i.id = x.item_id and i.cancel_at is null
                      cross join lateral (select distinct z.s from unnest(x.stg) z(s)) u join public.stages g on g.name = u.s group by 1, 2) a
        full join public.lsx_stage b on b.lsx = a.lsx and b.stage = a.s
       where a.lsx is null or b.lsx is null or a.n <> b.n or a.q <> b.q or a.k <> b.k)
  union all select 'Tìm nhiều giá trị ở ' || x, coalesce(strpos((select prosrc from pg_proc where oid = to_regprocedure('public.' || x)), 'v81_pats(') > 0, false)
    from unnest(array['ovw_page(text, text, text, int, text, text[])','ovw_cats(text, text, text[])','v81_rep_ctx(jsonb)','ho_list(text, text, text, text, int)','his_page(text, timestamptz, int)','his_export(text, text, int)','bb_list(text, text, int)',
      'bb_pending(text, text, int)','bbgh_hist(text, bigint, int)','esign_list(text, text, text, int)','esign_bbgh_list(text, int)','esign_bbgh_recent(text, int, bigint, int)','qc_lots(jsonb, text, int)','cancel_lsx(text)']) x
  union all select 'Tổng quan: biểu đồ theo mã hạng mục (ovw_cats)', to_regprocedure('public.ovw_cats(text, text, text[])') is not null
  union all select 'Version LSX (nest_mark)', to_regprocedure('public.nest_mark(text[])') is not null and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'lsx_summary' and column_name = 'ver')
  union all select 'Chặn 2 dòng cùng số Mục, Kiểm tra LSX', to_regprocedure('public.lsx_check()') is not null and (select count(*) from pg_trigger where tgrelid = 'public.items'::regclass and tgname in ('trg_items_ino_ins', 'trg_items_ino_upd') and tgenabled <> 'D') = 2
  union all select 'Import theo BOM bắt buộc PO', coalesce(strpos((select prosrc from pg_proc where oid = to_regprocedure('public.import_bom(jsonb, text)')), 'Thiếu PO') > 0, false)
  union all select 'Tên tương đương của công đoạn', to_regclass('public.stage_alias') is not null and to_regprocedure('public.stage_alias_add(jsonb)') is not null and to_regprocedure('public.stage_alias_set(text, jsonb)') is not null
  union all select 'Đã gỡ hàm của tab Chi tiết hủy', to_regprocedure('public.cancel_page(jsonb, text, int)') is null and to_regprocedure('public.cancel_kpi(jsonb)') is null
  union all select 'Chi tiết hủy: chặn ghi ở ' || x, exists (select 1 from pg_trigger t join pg_class c on c.oid = t.tgrelid where c.relnamespace = 'public'::regnamespace and c.relname = x and t.tgname = 'trg_item_off' and t.tgenabled <> 'D')
    from unnest(array['progress','handover','bb_scan']) x
  union all select 'Biểu đồ Tổng quan (ovw_stats)', to_regprocedure('public.ovw_stats(text, text[])') is not null
  union all select 'Mọi bảng đều bật RLS', not exists (select 1 from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' and not relrowsecurity)
)
select muc, case when ok then 'OK' else 'THIẾU' end as ket_qua from c order by ok, muc;
