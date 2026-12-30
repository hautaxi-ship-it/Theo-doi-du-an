-- =====================================================================
-- 0051: lệnh F — "Sửa từ công đoạn" không được sau công đoạn GÂY lỗi (trước đây chỉ chặn sau công đoạn phát hiện).
-- Công đoạn gây lỗi đứng trước hoặc trùng công đoạn phát hiện đã chặn từ 0050. Chạy lại an toàn.
-- =====================================================================
do $$ declare d text := pg_get_functiondef('public.lsx_f_tao(jsonb)'::regprocedure);
  cu text := 'if tu.k > ph.k then raise exception ''Công đoạn bắt đầu sửa không thể nằm sau công đoạn phát hiện''; end if;';
  moi text := 'if tu.k > gay.k then raise exception ''Công đoạn bắt đầu sửa không thể nằm sau công đoạn gây lỗi''; end if;';
begin
  if position(moi in d) = 0 then
    if position(cu in d) = 0 then raise exception 'lsx_f_tao không còn đoạn kiểm tra mong đợi'; end if;
    execute replace(d, cu, moi);
  end if;
end $$;

insert into public.app_migrations (version, name) values ('0051', 'f_sua_tu_cong_doan') on conflict (version) do nothing;
notify pgrst, 'reload schema';
