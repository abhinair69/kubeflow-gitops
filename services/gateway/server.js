const express = require("express");
const app = express();
const PORT = 3000;

const QUOTES_API = process.env.QUOTES_API_URL || "http://quotes-api:5000";

app.use(express.json());

app.get("/health", (req, res) => {
  res.json({ status: "healthy", service: "gateway" });
});

app.get("/api/quote", async (req, res) => {
  try {
    const response = await fetch(`${QUOTES_API}/api/quote`);
    const data = await response.json();
    res.json({ ...data, servedBy: "gateway" });
  } catch (err) {
    res.status(502).json({ error: "quotes-api unavailable", detail: err.message });
  }
});

app.get("/api/quotes", async (req, res) => {
  try {
    const response = await fetch(`${QUOTES_API}/api/quotes`);
    const data = await response.json();
    res.json(data);
  } catch (err) {
    res.status(502).json({ error: "quotes-api unavailable", detail: err.message });
  }
});

app.get("/api/health/all", async (req, res) => {
  const services = { gateway: "healthy" };
  try {
    const resp = await fetch(`${QUOTES_API}/health`);
    const data = await resp.json();
    services["quotes-api"] = data.status;
  } catch {
    services["quotes-api"] = "unreachable";
  }
  res.json(services);
});

app.listen(PORT, "0.0.0.0", () => {
  console.log(`Gateway running on port ${PORT}`);
});
