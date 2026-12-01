import Link from "next/link";
import { PendingLink } from "@/components/pending-link";
import { FilterForm } from "@/components/filter-form";
import { requireFinance } from "@/features/finance/queries";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { Pagination, listParams } from "@/features/sales/list-controls";
import { formatMoney } from "@/features/sales/money";
import type { SupplierDirectory } from "@/features/suppliers/types";

export const metadata = { title: "Proveedores | La Imprenta" };

export default async function SuppliersPage({ searchParams }: {
  searchParams: Promise<{ page?: string; q?: string }>;
}) {
  await requireFinance();
  const { page, search } = listParams(await searchParams);
  const db = await createSupabaseServerClient();
  const { data, error } = await db.rpc("supplier_directory", {
    p_query: search,
    p_offset: (page - 1) * 20,
  });
  if (error) throw new Error("No pudimos cargar los proveedores.");
  const directory = data as SupplierDirectory;

  return <main className="users-page">
    <div className="users-heading">
      <div><span className="eyebrow">COMPRAS Y CUENTAS CORRIENTES</span><h1>Proveedores.</h1></div>
      <div className="form-actions">
        <Link className="button secondary" href="/panel/proveedores/compras/nueva">+ Registrar compra</Link>
        <Link className="button dark" href="/panel/proveedores/nuevo">+ Nuevo proveedor</Link>
      </div>
    </div>
    <section className="business-card" aria-label="Deuda con proveedores">
      <dl className="data-grid">
        <div><dt>Deuda total con proveedores</dt><dd><strong>{formatMoney(directory.pending_balance)}</strong></dd></div>
        {search && <div><dt>Deuda de los proveedores encontrados</dt><dd>{formatMoney(directory.filtered_balance)}</dd></div>}
      </dl>
      <p className="field-help">Compras pendientes de pago, descontados los pagos y cruces con pedidos. El total general incluye todas las páginas.</p>
    </section>
    <FilterForm className="users-filters">
      <label>Buscar por nombre, teléfono o CUIT<input name="q" type="search" maxLength={100} defaultValue={search} /></label>
      <button className="button secondary">Buscar</button>
      {search && <Link href="/panel/proveedores">Limpiar</Link>}
    </FilterForm>
    <p className="results-count">{directory.total} proveedores</p>
    {directory.suppliers.length ? <div className="users-table-wrap">
      <table className="users-table">
        <thead><tr><th scope="col">Proveedor</th><th scope="col">Contacto</th><th scope="col">Le debemos</th><th scope="col">Ficha</th></tr></thead>
        <tbody>{directory.suppliers.map(supplier => <tr key={supplier.id}>
          <th scope="row">{supplier.display_name} {supplier.is_customer && <span className="pill">También cliente</span>}</th>
          <td>{supplier.contact_name}<span className="member-email">{supplier.phone}</span></td>
          <td className="money-cell"><strong>{formatMoney(supplier.pending_balance)}</strong></td>
          <td><PendingLink className="edit-member" href={`/panel/proveedores/${supplier.id}`} pendingLabel="Abriendo ficha…">Ver ficha ↗</PendingLink></td>
        </tr>)}</tbody>
      </table>
    </div> : <div className="empty-team"><h2>No encontramos proveedores.</h2></div>}
    <Pagination base="/panel/proveedores" page={page} count={directory.total} search={search} />
  </main>;
}
