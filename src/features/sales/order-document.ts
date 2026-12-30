import { orderItemBase } from "./vat";
import type { Order, OrderItem } from "./types";

// Proyección explícita: nunca pasar al PDF la ficha completa ni notas internas.
export function customerOrderDocument(order: Order, items: OrderItem[], money?: import("@/features/finance/shared").OrderMoney) {
  const customer = order.customer_snapshot;
  return {
    kind: "order" as const,
    noCharge: order.no_charge===true,
    workDescription: order.work_description??"",
    number: order.number,
    date: order.created_at,
    customer: {
      name: customer.display_name, contact: customer.contact_name, phone: customer.phone,
      email: customer.email, address: customer.address, cuit: customer.cuit,
    },
    items: items.map(item => ({ description:item.client_description?.trim()||item.description, specifications:"", quantity:item.quantity, amount:order.no_charge?0:item.amount, withVat:!order.no_charge&&item.with_vat===true, base:order.no_charge?0:orderItemBase(item), vat:order.no_charge?0:Number(item.vat_amount??0) })),
    total: order.no_charge?0:order.total,
    settled:money?.settled??0,deposit: money?.deposit ?? 0, paid: money?.paid ?? 0, balance: order.no_charge?0:money?.balance ?? Number(order.total),
  };
}

export type CustomerOrderDocument = ReturnType<typeof customerOrderDocument>;
