-- Deuda por proveedor y totales anteriores a la paginación.
-- Mismo saldo de compras que la ficha: descontados pagos y cruces automáticos.
create or replace function public.supplier_directory(p_query text default '',p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if not private.has_team_role('finance') then
  raise exception using errcode='42501',message='Necesitás el rol Finanzas.';
 end if;
 if p_query is null or length(p_query)>100 or p_offset is null or p_offset<0 or p_offset>2000000 then
  raise exception using errcode='22023',message='Revisá la búsqueda.';
 end if;
 with purchase_debts as (
  select supplier_id,sum(private.purchase_balance(id)) as pending_balance
  from public.supplier_purchases group by supplier_id
 ), balances as (
  select c.id,c.display_name,c.phone,c.contact_name,c.cuit,c.is_customer,c.is_supplier,
   greatest(coalesce(p.pending_balance,0),0) as pending_balance
  from public.customers c left join purchase_debts p on p.supplier_id=c.id
  where c.is_supplier
 ), filtered as (
  select * from balances where p_query='' or strpos(lower(display_name),lower(p_query))>0
   or strpos(phone,p_query)>0 or strpos(cuit,p_query)>0
 ), page as (
  select id,display_name,phone,contact_name,is_customer,is_supplier,pending_balance
  from filtered order by display_name,id limit 20 offset p_offset
 )
 select jsonb_build_object(
  'total',(select count(*) from filtered),
  'pending_balance',(select coalesce(sum(pending_balance),0) from balances),
  'filtered_balance',(select coalesce(sum(pending_balance),0) from filtered),
  'suppliers',coalesce((select jsonb_agg(to_jsonb(page) order by display_name,id) from page),'[]'::jsonb)
 ) into result;
 return result;
end $$;
revoke all on function public.supplier_directory(text,integer) from public,anon;
grant execute on function public.supplier_directory(text,integer) to authenticated;
