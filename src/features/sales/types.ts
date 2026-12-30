export type Customer = {
  is_customer?:boolean;is_supplier?:boolean;id: string; display_name: string; contact_name: string; phone: string;
  email: string; address: string; cuit: string; notes: string; version: number;
};
export type QuoteItem = { alternative_id?:string; client_description?: string; technical_sheet?: import("@/features/production/technical-sheet").TechnicalSheet; description: string; specifications: string; quantity: number; amount: string | number };
export type Quote = {
  id: string; number: number; status: "draft" | "approved"; version: number; revision: number;
  selected_alternative_id?:string|null; current_version_id: string; created_at: string; approved_at: string | null; approval_note: string | null;
  customer_id: string | null;
};
export type QuoteVersion = { id: string; revision: number; recipient_name: string; recipient_phone: string; recipient_contact?:string; notes: string; created_at: string; customer_id: string | null };
export type Order = {
  no_charge?: boolean; no_charge_closed_at?: string | null; charge_revision?: number;
  id: string; number: number; quote_id: string | null; quote_version_id: string | null; customer_id: string;
  customer_snapshot: Omit<Customer, "version" | "cuit"> & { cuit?: string }; total: string | number; notes: string; invoiced: boolean; created_at: string; work_description?:string; technical_sheet?:import("@/features/production/technical-sheet").TechnicalSheet; production_revision?: number; assigned_to?:string|null; assignment_revision?:number;source_order_id?:string|null;
};
export type OrderItem = QuoteItem & { with_vat?: boolean; vat_amount?: number | string; id: string; position: number; production_status: "pending" | "completed"; completion_note?: string; completed_at?: string | null };
export type FormState = { error?: string };

export type QuoteAlternative={id:string;name:string;position:number;items:QuoteItem[]};
