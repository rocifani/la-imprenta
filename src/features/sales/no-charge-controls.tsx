"use client";
import { useActionState } from "react";
import { ConfirmedForm } from "@/components/confirmed-form";
import { changeNoCharge } from "./actions";

function NoChargeAction({id,revision,operation,label,title,description}:{id:string;revision:number;operation:"mark"|"unmark"|"close";label:string;title:string;description:string}){
 const [state,action,pending]=useActionState(changeNoCharge,{});
 return <ConfirmedForm action={action} pending={pending} title={title} description={description}>
  <input type="hidden" name="order_id" value={id}/><input type="hidden" name="charge_revision" value={revision}/><input type="hidden" name="operation" value={operation}/>
  {state.error&&<p className="form-alert" role="alert">{state.error}</p>}
  <button className={operation==="close"?"button dark":"button secondary"} disabled={pending}>{pending?"Guardando…":label}</button>
 </ConfirmedForm>;
}
export function NoChargeControls({id,revision,noCharge,closed,canClose,blocked}:{id:string;revision:number;noCharge:boolean;closed:boolean;canClose:boolean;blocked:boolean}){
 return <section className="business-card"><h2>Condición de cobro</h2>
  <p><strong>{noCharge?(closed?"Sin cargo · Cerrada":"Sin cargo"):"Con cargo"}</strong></p>
  {noCharge&&<p className="field-help">El precio se conserva como referencia interna. Esta nota no genera deuda ni recibe cobros.</p>}
  {closed?<p>La nota está cerrada sin cargo y ya no aparece en el resumen del cliente.</p>:blocked?<p className="field-help">No se puede cambiar esta condición porque hay señas, cobros, cruces con compras o facturación.</p>:<div className="form-actions">
   {noCharge?<>
    {canClose?<NoChargeAction id={id} revision={revision} operation="close" label="Cerrar sin cargo" title="¿Cerrar esta nota sin cargo?" description="Se quitará del resumen del cliente. No se registrará ningún cobro ni ingreso de dinero."/>:<p className="field-help">Podrás cerrarla sin cargo cuando terminen todos sus trabajos.</p>}
    <NoChargeAction id={id} revision={revision} operation="unmark" label="Volver a con cargo" title="¿Volver a cobrar esta nota?" description="Los trabajos terminados volverán a generar deuda por su precio de referencia. Se aplicarán los saldos y cruces disponibles del cliente."/>
   </>:<NoChargeAction id={id} revision={revision} operation="mark" label="Marcar sin cargo" title="¿Marcar esta nota sin cargo?" description="Se conserva el precio interno, pero la nota deja de generar deuda. Al terminar producción aparecerá como Sin cargo en el resumen del cliente hasta que la cierres."/>}
  </div>}
 </section>;
}
