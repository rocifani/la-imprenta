-- Borrado físico solo de fichas sin ninguna asociación, incluido historial comercial.
create function private.customer_has_associations(p_id uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.orders where customer_id=p_id)
 or exists(select 1 from public.quotes where customer_id=p_id)
 or exists(select 1 from public.quote_versions where customer_id=p_id)
 or exists(select 1 from public.customer_payments where customer_id=p_id)
 or exists(select 1 from public.supplier_purchases where supplier_id=p_id)
 or exists(select 1 from public.money_movements where supplier_id=p_id);
$$;
revoke all on function private.customer_has_associations(uuid) from public,anon,authenticated;

create function public.customer_delete_status(p_id uuid)
returns boolean language plpgsql stable security definer set search_path='' as $$
begin
 if not private.has_team_role('designer') then raise exception using errcode='42501',message='Necesitás el rol Diseño.'; end if;
 return exists(select 1 from public.customers where id=p_id and is_customer) and not private.customer_has_associations(p_id);
end $$;

create function public.delete_customer(p_id uuid,p_version integer)
returns uuid language plpgsql security definer set search_path='' as $$
declare target public.customers%rowtype;
begin
 if not private.has_team_role('designer') then raise exception using errcode='42501',message='Necesitás el rol Diseño.'; end if;
 if p_id is null or p_version is null or p_version<1 then raise exception using errcode='22023',message='Recargá la ficha antes de eliminar.'; end if;
 -- Mismo orden que los flujos de cobros y alta de pedidos: contacto financiero, edición, fila.
 perform pg_advisory_xact_lock(hashtextextended(p_id::text,91827));
 perform pg_advisory_xact_lock(hashtextextended(p_id::text,0));
 select * into target from public.customers where id=p_id for update;
 if not found then return p_id; end if;
 if not target.is_customer then raise exception using errcode='23514',message='Esta ficha no es un cliente.'; end if;
 if target.version<>p_version then raise exception using errcode='40001',message='El cliente cambió. Recargá la ficha antes de eliminar.'; end if;
 if private.customer_has_associations(p_id) then raise exception using errcode='23514',message='No se puede eliminar: tiene presupuestos, notas, cobros, compras o pagos asociados.'; end if;
 begin
  delete from public.customers where id=p_id;
 exception when foreign_key_violation then
  raise exception using errcode='23514',message='No se puede eliminar: tiene registros asociados. Recargá la ficha.';
 end;
 return p_id;
end $$;
revoke all on function public.customer_delete_status(uuid),public.delete_customer(uuid,integer) from public,anon;
grant execute on function public.customer_delete_status(uuid),public.delete_customer(uuid,integer) to authenticated;
