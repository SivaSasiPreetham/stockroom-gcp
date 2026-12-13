const editor = document.querySelector("#order-lines");
const addLine = document.querySelector("#add-line");
const currency = new Intl.NumberFormat("en-US", { style: "currency", currency: "USD" });

function updateTotals() {
  const lines = Array.from(editor.querySelectorAll(".order-line"));
  let total = 0;
  lines.forEach((line) => {
    const select = line.querySelector("select");
    const item = select.selectedOptions[0];
    const quantity = line.querySelector("input").valueAsNumber;
    const amount = Number(item?.dataset.price || 0) * (Number.isInteger(quantity) && quantity > 0 ? quantity : 0);
    line.querySelector("[data-line-total]").textContent = currency.format(amount / 100);
    line.querySelector("[data-remove]").disabled = lines.length === 1;
    total += amount;
  });
  addLine.disabled = lines.length >= 50;
  document.querySelector("#order-total").textContent = currency.format(total / 100);
}

addLine.addEventListener("click", () => {
  editor.append(document.querySelector("#line-template").content.cloneNode(true));
  editor.lastElementChild.querySelector("select").focus();
  updateTotals();
});

editor.addEventListener("click", (event) => {
  const remove = event.target.closest("[data-remove]");
  if (remove && editor.children.length > 1) {
    const row = remove.closest(".order-line");
    const next = row.previousElementSibling || row.nextElementSibling;
    row.remove();
    next.querySelector("select").focus();
    updateTotals();
  }
});

editor.addEventListener("input", updateTotals);
editor.addEventListener("change", updateTotals);
updateTotals();
