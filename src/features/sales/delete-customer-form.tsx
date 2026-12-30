"use client";
import { useActionState } from "react";
import { ConfirmedForm } from "@/components/confirmed-form";
import { deleteCustomer } from "./actions";

export function DeleteCustomerForm({ id, name, version, isSupplier }: { id: string; name: string; version: number; isSupplier: boolean }) {
  const [state, action, pending] = useActionState(deleteCustomer, {});
  const description = "Se eliminará definitivamente esta ficha. No se puede deshacer." + (isSupplier ? " Como también es proveedor, se eliminará la misma ficha del listado de proveedores." : "");
  return <ConfirmedForm action={action} pending={pending} title={`¿Eliminar a ${name}?`} description={description} className="delete-order-form">
    <input type="hidden" name="id" value={id} /><input type="hidden" name="version" value={version} />
    {state.error && <p role="alert" className="form-alert">{state.error}</p>}
    <button className="button danger" disabled={pending}>{pending ? "Eliminando…" : "Eliminar cliente definitivamente"}</button>
  </ConfirmedForm>;
}
