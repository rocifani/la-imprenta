import test from "node:test";
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { PDFDocument } from "pdf-lib";
import { customerOrderDocument } from "../src/features/sales/order-document";
import { buildCommercialPdf, PdfCharacterError } from "../src/features/sales/commercial-pdf";
import { loadPdfAssets } from "../src/features/sales/pdf-assets";
import type { Order, OrderItem, Quote, QuoteVersion } from "../src/features/sales/types";
import { customerQuoteDocument } from "../src/features/sales/quote-document";

const order: Order = {
  id: "fixture", number: 146, quote_id: "private-quote-id", quote_version_id: "private-version-id", customer_id: "private-customer-id",
  customer_snapshot: { id: "private-customer-id", display_name: "Comercio de ejemplo", contact_name: "María Pérez", phone: "341 000 0000", email: "ejemplo@example.test", cuit: "20123456786", address: "Dirección de ejemplo, Rosario", notes: "NOTA PRIVADA DEL CLIENTE" },
  total: "96000.00", notes: "COSTO INTERNO NO COMPARTIR", invoiced: false, created_at: "2026-10-25T14:00:00Z",
};
const items: OrderItem[] = [{ id: "private-item-id", position: 1, description: "Imanes full color", client_description:"Imanes full color para promoción", technical_sheet:{observations:"FICHA TECNICA PRIVADA"}, specifications: "Tamaño 7 × 5 cm. Impresión full color. Corte láser.", quantity: 500, amount: "96000.00", production_status: "pending", completion_note: "COMENTARIO PRIVADO DEL OPERARIO", completed_at: null }];

test("La versión para clientes excluye notas privadas, identificadores y avance interno", () => {
  const content = JSON.stringify(customerOrderDocument(order, items));
  for (const value of ["NOTA PRIVADA", "COSTO INTERNO", "private-", "production_status", "invoiced", "COMENTARIO PRIVADO", "completion_note", "FICHA TECNICA PRIVADA", "Tamaño 7 × 5 cm"]) assert.ok(!content.includes(value), value);
  assert.ok(content.includes("Imanes full color"));
});

test("Genera una nota corta con logo y texto español", async () => {
  const bytes = await buildCommercialPdf(customerOrderDocument(order, items), await loadPdfAssets());
  const document = await PDFDocument.load(bytes);
  assert.equal(document.getPageCount(), 1);
  assert.equal(document.getTitle(), "Nota de pedido NP-000146");
  await mkdir("tmp/pdfs", { recursive: true });
  await writeFile("tmp/pdfs/nota-cliente-ejemplo.pdf", bytes);
});

test("Conserva descripciones largas en varias páginas", async () => {
  const longItems = Array.from({ length: 8 }, (_, index) => ({ ...items[0], position: index + 1, description: `Trabajo ${index + 1}: folletos, etiquetas y tarjetas personalizadas`, client_description: "Descripción comercial extensa de folletos y tarjetas para el cliente. ".repeat(12), specifications: "Papel ilustración de 115 g. Frente y dorso, tamaño 10 × 15 cm. Terminación especial y corte. ".repeat(10), amount: "12000.00" }));
  const bytes = await buildCommercialPdf(customerOrderDocument(order, longItems), await loadPdfAssets());
  const document = await PDFDocument.load(bytes);
  assert.ok(document.getPageCount() > 1);
  await mkdir("tmp/pdfs", { recursive: true });
  await writeFile("tmp/pdfs/nota-cliente-multipagina.pdf", bytes);
});

test("No entrega un documento con caracteres que la fuente no puede representar", async () => {
  const data = customerOrderDocument(order, items);
  data.customer.name = "Comercio 🛸";
  await assert.rejects(buildCommercialPdf(data, await loadPdfAssets()), PdfCharacterError);
});

const quote: Quote = { id: "private-quote", number: 45, status: "approved", version: 3, revision: 2, current_version_id: "private-v2", created_at: "2026-10-25T14:00:00Z", approved_at: "2026-10-25T15:00:00Z", approval_note: "COMENTARIO INTERNO DE APROBACION", customer_id: "private-customer" };
const quoteVersion: QuoteVersion = { id: "private-v2", revision: 2, recipient_name: "María Pérez", recipient_phone: "341 000 0000", notes: "Condición de ejemplo: precio final del trabajo detallado.", created_at: "2026-10-25T14:00:00Z", customer_id: "private-customer" };

test("El presupuesto usa la versión elegida y excluye el comentario interno de aprobación", () => {
  const data = customerQuoteDocument(quote, { ...quoteVersion, revision: 1, recipient_name: "Destinatario original" }, items);
  assert.equal(data.status, "draft");
  assert.equal(data.customer.name, "Destinatario original");
  assert.equal(data.revision, 1);
  assert.equal(data.total, 96000);
  assert.ok(!JSON.stringify(data).includes("COMENTARIO INTERNO"));
  assert.ok(!JSON.stringify(data).includes("private-"));
});

test("Genera PDF de presupuestos aprobados y versiones anteriores como borrador", async () => {
  await mkdir("tmp/pdfs", { recursive: true });
  for (const revision of [1, 2]) {
    const data = customerQuoteDocument(quote, { ...quoteVersion, revision }, items);
    const bytes = await buildCommercialPdf(data, await loadPdfAssets());
    const pdf = await PDFDocument.load(bytes);
    assert.equal(pdf.getPageCount(), 1);
    assert.equal(pdf.getTitle(), `Presupuesto PP-000045 - versión ${revision}`);
    await writeFile(`tmp/pdfs/presupuesto-cliente-v${revision}.pdf`, bytes);
  }
});

 test("El PDF de la nota muestra seña y saldo con cobros posteriores", async()=>{
 const money={total:96000,deposit:20000,paid:30000,balance:66000,due_total:96000,due_balance:66000,advance:0,overdue:false};
 const data=customerOrderDocument(order,items,money);
 assert.equal(data.deposit,20000);assert.equal(data.paid,30000);assert.equal(data.balance,66000);
 const bytes=await buildCommercialPdf(data,await loadPdfAssets());
 await writeFile("tmp/pdfs/nota-con-sena.pdf",bytes);
 assert.ok(bytes.length>1000);
 });

test("El PDF comercial recibe descripción general sin la ficha técnica común",async()=>{const data=customerOrderDocument({...order,work_description:"Imanes de animales: delfines y tortugas",technical_sheet:{observations:"TECNICA GENERAL PRIVADA"}},items);assert.equal(data.workDescription,"Imanes de animales: delfines y tortugas");assert.ok(!JSON.stringify(data).includes("TECNICA GENERAL PRIVADA"));await writeFile("tmp/pdfs/nota-cliente-general.pdf",await buildCommercialPdf(data,await loadPdfAssets()));});

test("La nota general extensa continúa en páginas nuevas sin perder su final",async()=>{const data=customerOrderDocument({...order,work_description:("Descripción general del trabajo y sus modelos.\n".repeat(40))+"FIN_NOTA_GENERAL"},items);const bytes=await buildCommercialPdf(data,await loadPdfAssets());assert.ok((await PDFDocument.load(bytes)).getPageCount()>1);await writeFile("tmp/pdfs/nota-general-extensa.pdf",bytes);});

test("Genera una nota mixta con base, IVA por línea y total", async () => {
  const document = customerOrderDocument({ ...order, total: 171.61 }, [
    { ...items[0], amount: 121.61, with_vat: true, vat_amount: 21.11 },
    { ...items[0], id: "second", position: 2, client_description: "Tarjetas sin IVA", amount: 50 },
  ]);
  assert.deepEqual(document.items.map(item => [item.base, item.vat, item.amount]), [[100.50, 21.11, 121.61], [50, 0, 50]]);
  const pdf = await buildCommercialPdf(document, await loadPdfAssets());
  assert.equal((await PDFDocument.load(pdf)).getPageCount(), 1);
  await mkdir("tmp/pdfs", { recursive: true });
  await writeFile("tmp/pdfs/nota-iva-mixto.pdf", pdf);
});

test("El PDF de la nota distingue cruces de compras de dinero cobrado",async()=>{
 const data=customerOrderDocument(order,items,{total:96000,paid:20000,deposit:20000,balance:36000,due_total:96000,due_balance:36000,advance:0,overdue:false,settled:40000});
 assert.equal(data.paid,20000);assert.equal(data.settled,40000);assert.equal(data.balance,36000);
 const bytes=await buildCommercialPdf(data,await loadPdfAssets());await writeFile("tmp/pdfs/nota-con-cruce.pdf",bytes);
});


test("PDF comercial sin cargo conserva cantidades y oculta precio e IVA de referencia",async()=>{
 const doc=customerOrderDocument({...order,no_charge:true,total:987654.32},items.map(i=>({...i,amount:987654.32,with_vat:true,vat_amount:171411.08})));
 assert.equal(doc.noCharge,true);assert.equal(doc.total,0);assert.equal(doc.balance,0);
 assert.equal(doc.items[0].amount,0);assert.equal(doc.items[0].vat,0);assert.equal(doc.items[0].withVat,false);
 assert.ok(!JSON.stringify(doc).includes("987654"));
 const bytes=await buildCommercialPdf(doc,await loadPdfAssets());
 assert.equal((await PDFDocument.load(bytes)).getPageCount(),1);
 await writeFile("tmp/pdfs/nota-sin-cargo.pdf",bytes);
});
