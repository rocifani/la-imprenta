export function argentinaToday(){return new Intl.DateTimeFormat("en-CA",{timeZone:"America/Argentina/Buenos_Aires",year:"numeric",month:"2-digit",day:"2-digit"}).format(new Date());}
export const methodLabels:Record<string,string>={cash:"Efectivo",transfer:"Transferencia",card:"Tarjeta",check:"Cheque",other:"Otro"};
export type OrderMoney={settled?:number;due_total:number;due_balance:number;advance:number;total:number;paid:number;deposit:number;balance:number;overdue:boolean};
export type FinanceOrder={invoiced?:boolean;no_charge?:boolean;no_charge_closed_at?:string|null;charge_revision?:number;can_close_no_charge?:boolean;reference_total?:number;settled?:number;id:string;number:number;created_at:string;customer_name:string;total:number;paid:number;balance:number;overdue:boolean};
export type Movement={id:string;kind:"offset"|"deposit"|"payment"|"expense"|"customer_credit"|"credit_application";customer_payment_id?:string|null;supplier_id?:string|null;order_id:string|null;order_number?:number;customer_name?:string;amount:number;paid_on:string;method:string;description:string};
export type MonthData={income:number;expenses:number;net:number;total:number;movements:Movement[]};
