-- Una bonificación conserva el precio de referencia, pero nunca genera deuda ni caja.
alter table public.orders
 add column no_charge boolean not null default false,
 add column no_charge_closed_at timestamptz,
 add column no_charge_closed_by uuid references auth.users(id),
 add column charge_revision integer not null default 1,
 add constraint no_charge_closure check ((no_charge_closed_at is null and no_charge_closed_by is null) or (no_charge and no_charge_closed_at is not null and no_charge_closed_by is not null));

create function public.set_order_no_charge(p_order_id uuid,p_revision integer,p_no_charge boolean,p_close boolean default false)
returns uuid language plpgsql security definer set search_path='' as $$
declare target public.orders%rowtype;
begin
 if not(private.has_team_role('designer') or private.has_team_role('finance')) then raise exception using errcode='42501',message='Necesitás el rol Diseño o Finanzas.'; end if;
 if p_order_id is null or p_revision is null or p_revision<1 or p_no_charge is null or p_close is null or (p_close and not p_no_charge) then raise exception using errcode='22023',message='Revisá la acción Sin cargo.'; end if;
 perform pg_advisory_xact_lock(hashtextextended((select customer_id::text from public.orders where id=p_order_id),91827));
 select * into target from public.orders where id=p_order_id for update;
 if not found then raise exception using errcode='P0002',message='La nota no existe.'; end if;
 -- Un reintento del mismo cierre no crea movimientos ni vuelve a modificar la nota.
 if target.no_charge=p_no_charge and ((p_close and target.no_charge_closed_at is not null) or (not p_close and target.no_charge_closed_at is null)) then return p_order_id; end if;
 if target.charge_revision<>p_revision then raise exception using errcode='40001',message='La condición de la nota cambió. Recargá antes de continuar.'; end if;
 if target.no_charge_closed_at is not null then raise exception using errcode='23514',message='La nota ya se cerró sin cargo.'; end if;
 if target.invoiced or exists(select 1 from public.money_movements where order_id=p_order_id) or exists(select 1 from public.contact_setoffs where order_id=p_order_id) then raise exception using errcode='23514',message='No se puede cambiar Sin cargo si hay señas, cobros, cruces con compras o facturación.'; end if;
 if p_close and (not target.no_charge or not exists(select 1 from public.order_items where order_id=p_order_id) or exists(select 1 from public.order_items where order_id=p_order_id and production_status<>'completed')) then raise exception using errcode='23514',message='Para cerrar sin cargo, la nota debe estar marcada Sin cargo y tener todos sus trabajos terminados.'; end if;
 update public.orders set no_charge=p_no_charge,charge_revision=charge_revision+1,
 no_charge_closed_at=case when p_close then now() else null end,no_charge_closed_by=case when p_close then auth.uid() else null end where id=p_order_id;
 if not p_no_charge then perform private.reconcile_contact(target.customer_id); end if;
 return p_order_id;
end $$;
revoke all on function public.set_order_no_charge(uuid,integer,boolean,boolean) from public,anon;
grant execute on function public.set_order_no_charge(uuid,integer,boolean,boolean) to authenticated;

-- Defensa central: ninguna vía de cobro o imputación puede ingresar dinero en una nota sin cargo.
create function private.reject_no_charge_income()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.order_id is not null then
  perform 1 from public.orders where id=new.order_id for update;
  if exists(select 1 from public.orders where id=new.order_id and no_charge) then raise exception using errcode='23514',message='Esta nota es sin cargo. No admite señas, cobros ni imputaciones de dinero.'; end if;
 end if;
 return new;
end $$;
revoke all on function private.reject_no_charge_income() from public,anon,authenticated;
create trigger no_charge_income before insert or update on public.money_movements for each row execute function private.reject_no_charge_income();

create or replace function private.completed_charge(p_order_id uuid)
returns numeric language sql stable security definer set search_path='' as $$
 select coalesce(sum(i.amount),0) from public.order_items i join public.orders o on o.id=i.order_id
 where i.order_id=p_order_id and i.production_status='completed' and not o.no_charge;
$$;

CREATE OR REPLACE FUNCTION private.customer_statement_sales(p_customer_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 with events as (
 select (coalesce(i.completed_at,o.created_at) at time zone 'America/Argentina/Buenos_Aires')::date as date,coalesce(i.completed_at,o.created_at) as recorded,i.id as key,0 as priority,'order'::text as kind,coalesce(nullif(i.client_description,''),i.description) as description,o.number as number,i.amount as debit,0::numeric as credit,null::text as method,'[]'::jsonb as allocations
 from public.orders o join public.order_items i on i.order_id=o.id and i.production_status='completed' where o.customer_id=p_customer_id and not o.no_charge
 union all
 select p.paid_on,p.created_at,p.id,1,'payment','Pago por cliente',null,0,p.amount,p.method,
 coalesce((select jsonb_agg(jsonb_build_object('number',o.number,'amount',m.amount) order by o.number,m.created_at,m.id) from public.money_movements m join public.orders o on o.id=m.order_id where m.customer_payment_id=p.id and exists(select 1 from public.order_items ci where ci.order_id=o.id and ci.production_status='completed')),'[]'::jsonb)
 from public.customer_payments p where p.customer_id=p_customer_id
 union all
 select m.paid_on,m.created_at,m.id,1,m.kind,case when m.kind='deposit' then 'Seña' else 'Pago' end,case when private.completed_charge(o.id)>0 then o.number else null end,0,m.amount,m.method,case when private.completed_charge(o.id)>0 then jsonb_build_array(jsonb_build_object('number',o.number,'amount',m.amount)) else '[]'::jsonb end
 from public.money_movements m join public.orders o on o.id=m.order_id
 where o.customer_id=p_customer_id and m.customer_payment_id is null and m.kind in ('deposit','payment')
 ), running as (
 select *,sum(debit-credit) over(order by date,recorded,priority,key rows unbounded preceding) as balance from events
 )
 select jsonb_build_object('debit',coalesce(sum(debit),0),'credit',coalesce(sum(credit),0),'balance',coalesce(sum(debit-credit),0),
 'entries',coalesce(jsonb_agg(jsonb_build_object('date',date,'description',description,'kind',kind,'number',number,'debit',debit,'credit',credit,'method',method,'balance',balance,'allocations',allocations) order by date,recorded,priority,key),'[]'::jsonb)) from running;
$function$;


CREATE OR REPLACE FUNCTION public.order_money(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare result jsonb;
begin
 if not(private.has_team_role('designer') or private.has_team_role('finance')) then raise exception using errcode='42501',message='Sin permiso para consultar el saldo.'; end if;
 select jsonb_build_object('settled',private.order_setoff(o.id),'due_total',private.completed_charge(o.id),'due_balance',greatest(private.completed_charge(o.id)-coalesce(sum(m.amount),0)-private.order_setoff(o.id),0),'advance',greatest(coalesce(sum(m.amount),0)-private.completed_charge(o.id),0),'total',o.total,'paid',coalesce(sum(m.amount),0),'deposit',coalesce(sum(m.amount) filter(where m.kind='deposit'),0),
  'no_charge',o.no_charge,'no_charge_closed_at',o.no_charge_closed_at,'charge_revision',o.charge_revision,'balance',case when o.no_charge then 0 else o.total-coalesce(sum(m.amount),0)-private.order_setoff(o.id) end,'overdue',o.created_at<=now()-interval '15 days' and private.completed_charge(o.id)>coalesce(sum(m.amount),0)+private.order_setoff(o.id)) into result
 from public.orders o left join public.money_movements m on m.order_id=o.id where o.id=p_order_id group by o.id;
 return result;
end $function$;


CREATE OR REPLACE FUNCTION public.finance_orders(p_status text DEFAULT 'unpaid'::text, p_offset integer DEFAULT 0, p_id uuid DEFAULT NULL::uuid, p_customer_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare result jsonb;
begin
 if not private.has_team_role('finance') then raise exception using errcode='42501',message='Necesitás el rol Finanzas.'; end if;
 if p_status is null or p_status not in ('all','unpaid','overdue') or p_offset is null or p_offset<0 or p_offset>2000000 then raise exception using errcode='22023',message='Revisá los filtros.'; end if;
 with balances as(
 select b.id,b.number,(select invoiced from public.orders where id=b.id) as invoiced,(select no_charge from public.orders where id=b.id) as no_charge,(select no_charge_closed_at from public.orders where id=b.id) as no_charge_closed_at,(select charge_revision from public.orders where id=b.id) as charge_revision,not exists(select 1 from public.order_items where order_id=b.id and production_status<>'completed') as can_close_no_charge,(select total from public.orders where id=b.id) as reference_total,b.created_at,b.customer_snapshot->>'display_name' as customer_name,b.total,b.paid,b.settled,b.balance,
 b.created_at<=now()-interval '15 days' and b.balance>0 as overdue
 from private.completed_balances b where b.has_completed and (p_id is null or b.id=p_id) and (p_customer_id is null or b.customer_id=p_customer_id)
 ),filtered as(select * from balances where p_status='all' or(p_status='unpaid' and balance>0) or(p_status='overdue' and overdue)),
 page as(select * from filtered order by number desc limit 20 offset p_offset)
 select jsonb_build_object('pending_balance',(select coalesce(sum(balance),0) from balances where balance>0),'total',(select count(*) from filtered),'orders',coalesce((select jsonb_agg(to_jsonb(page) order by number desc) from page),'[]'::jsonb)) into result;
 return result;
end $function$;


CREATE OR REPLACE FUNCTION public.customer_completed_summary(p_customer_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare result jsonb;
begin
 if not private.has_team_role('designer') then raise exception using errcode='42501',message='Necesitás el rol Diseño.'; end if;
 with notes as (
 select b.id,b.number,o.no_charge,o.no_charge_closed_at,b.created_at,b.total,b.paid,b.settled,b.balance,b.total as completed_total,
 (select coalesce(jsonb_agg(jsonb_build_object('description',coalesce(nullif(i.client_description,''),i.description),'quantity',i.quantity,'amount',case when o.no_charge then 0 else i.amount end) order by i.position),'[]'::jsonb) from public.order_items i where i.order_id=b.id and i.production_status='completed') as items,
 (select coalesce(jsonb_agg(jsonb_build_object('date',m.paid_on,'amount',m.amount,'method',m.method,'kind',m.kind) order by m.paid_on,m.created_at,m.id),'[]'::jsonb) from public.money_movements m where m.order_id=b.id) as payments
 from private.completed_balances b join public.orders o on o.id=b.id where b.customer_id=p_customer_id and b.has_completed and (b.balance<>0 or (o.no_charge and o.no_charge_closed_at is null))
 )
 select jsonb_build_object('generated_at',now(),'account',private.customer_statement(c.id),
 -- Anticipos en notas sin terminar y crédito libre: se muestran a favor, nunca como deuda.
 'credit',private.customer_credit(c.id)+coalesce((select sum(paid) from private.completed_balances where customer_id=c.id and not has_completed),0),
 'customer',jsonb_build_object('id',c.id,'name',c.display_name,'cuit',c.cuit,'phone',c.phone,'email',c.email,'address',c.address),
 'balance',coalesce((select sum(balance) from notes),0),'orders',coalesce((select jsonb_agg(to_jsonb(n) order by n.number) from notes n),'[]'::jsonb)) into result from public.customers c where c.id=p_customer_id;
 return result;
end $function$;


CREATE OR REPLACE FUNCTION public.billing_queue(p_status text DEFAULT 'all'::text, p_offset integer DEFAULT 0, p_customer_id uuid DEFAULT NULL::uuid, p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_until timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare result jsonb;
begin
 if not private.has_team_role('billing') then raise exception using errcode='42501',message='Necesitás el rol Facturación.'; end if;
 if p_status is null or p_status not in ('pending','invoiced','all') or p_offset is null or p_offset<0 or p_offset>2000000
  or (p_from is not null and p_until is not null and p_from>=p_until) then
  raise exception using errcode='22023',message='Revisá los filtros.';
 end if;
 with summaries as (
  select o.id,o.number,o.created_at,o.customer_snapshot->>'display_name' as customer_name,sum(i.amount) as total,o.invoiced,o.invoiced_at,
   count(i.id) as item_count,count(i.id) filter(where i.production_status='completed') as completed_count
  from public.orders o join public.order_items i on i.order_id=o.id and i.with_vat
  where not o.no_charge and (p_customer_id is null or o.customer_id=p_customer_id)
   and (p_from is null or o.created_at>=p_from) and (p_until is null or o.created_at<p_until)
   and (p_status='all' or (p_status='invoiced' and o.invoiced) or (p_status='pending' and not o.invoiced))
  group by o.id
 ), page as(select * from summaries order by number desc limit 20 offset p_offset)
 select jsonb_build_object('total',(select count(*) from summaries),'orders',coalesce((select jsonb_agg(to_jsonb(page) order by number desc) from page),'[]'::jsonb)) into result;
 return result;
end $function$;


CREATE OR REPLACE FUNCTION public.billing_order(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare result jsonb;
begin
 if not private.has_team_role('billing') then raise exception using errcode='42501',message='Necesitás el rol Facturación.'; end if;
 select jsonb_build_object('id',o.id,'number',o.number,'created_at',o.created_at,'total',(select sum(i.amount) from public.order_items i where i.order_id=o.id and i.with_vat),
  'invoiced',o.invoiced,'invoiced_at',o.invoiced_at,
  'invoiced_by_name',(select m.display_name from public.team_members m where m.auth_user_id=o.invoiced_by),
  'customer',jsonb_build_object('name',o.customer_snapshot->>'display_name','cuit',o.customer_snapshot->>'cuit',
   'address',o.customer_snapshot->>'address','contact',o.customer_snapshot->>'contact_name',
   'phone',o.customer_snapshot->>'phone','email',o.customer_snapshot->>'email'),
  'items',coalesce((select jsonb_agg(jsonb_build_object('id',i.id,'description',i.description,
   'specifications',i.specifications,'quantity',i.quantity,'amount',i.amount,'with_vat',i.with_vat,'vat_amount',i.vat_amount,'production_status',i.production_status) order by i.position)
   from public.order_items i where i.order_id=o.id and i.with_vat),'[]'::jsonb)) into result
 from public.orders o where o.id=p_order_id and not o.no_charge and exists(select 1 from public.order_items i where i.order_id=o.id and i.with_vat);
 return result;
end $function$;


CREATE OR REPLACE FUNCTION public.billing_customers(p_query text DEFAULT ''::text, p_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(id uuid, display_name text, phone text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not private.has_team_role('billing') then raise exception using errcode='42501',message='Necesitás el rol Facturación.'; end if;
 if p_query is null or length(p_query)>100 then raise exception using errcode='22023',message='Revisá la búsqueda.'; end if;
 return query select c.id,c.display_name,c.phone from public.customers c
 where exists(select 1 from public.orders o join public.order_items i on i.order_id=o.id and i.with_vat where o.customer_id=c.id and not o.no_charge)
  and (p_id is null or c.id=p_id)
  and (p_query='' or strpos(lower(c.display_name),lower(p_query))>0 or strpos(c.phone,p_query)>0)
 order by c.display_name,c.id limit 20;
end $function$;


CREATE OR REPLACE FUNCTION public.mark_order_invoiced(p_order_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare target public.orders%rowtype;
begin
 if not private.has_team_role('billing') then raise exception using errcode='42501',message='Necesitás el rol Facturación.'; end if;
 select * into target from public.orders where id=p_order_id for update;
 if not found then raise exception using errcode='P0002',message='La nota de pedido no existe.'; end if;
 if not exists(select 1 from public.order_items where order_id=p_order_id and with_vat) then
  raise exception using errcode='23514',message='La nota no tiene ítems con IVA para facturar.';
 end if;
 if target.no_charge then raise exception using errcode='23514',message='La nota es sin cargo y no tiene un importe para facturar.'; end if;
 if target.invoiced then return target.id; end if;
 update public.orders set invoiced=true,invoiced_at=now(),invoiced_by=auth.uid() where id=p_order_id;
 return p_order_id;
end $function$;


