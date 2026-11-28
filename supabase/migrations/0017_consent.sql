-- Proof of consent (Art. 7 (1) GDPR): when, which version of the privacy notice, and the age class
-- ('16plus' = 16 or older, 'guardian' = under 16 with consent of the parents). Nothing else is stored (no birth date).
alter table member add column if not exists consent_at timestamptz;
alter table member add column if not exists consent_version text;
alter table member add column if not exists age_class text check (age_class in ('16plus', 'guardian'));

create or replace function record_consent(p_token text, p_age text, p_version text) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare m public.member;
begin
  perform public._guard_not_admin(p_token);
  m := public._me(p_token);
  if p_age is null or p_age not in ('16plus', 'guardian') then raise exception 'invalid_age'; end if;
  update public.member set consent_at = now(), consent_version = left(coalesce(p_version, ''), 20), age_class = p_age where id = m.id;
end $$;
revoke execute on function record_consent(text, text, text) from public;
grant execute on function record_consent(text, text, text) to anon, authenticated;
