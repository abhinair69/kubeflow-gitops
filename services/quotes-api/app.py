from flask import Flask, jsonify
import random

app = Flask(__name__)

QUOTES = [
    {"quote": "Automate everything you do more than twice.", "author": "DevOps Proverb"},
    {"quote": "If it hurts, do it more frequently.", "author": "Martin Fowler"},
    {"quote": "Infrastructure as code: if it's not in Git, it doesn't exist.", "author": "Kief Morris"},
    {"quote": "Monitoring is not just about alerts — it's about understanding.", "author": "Cindy Sridharan"},
    {"quote": "The goal is to automate yourself out of a job.", "author": "SRE Wisdom"},
    {"quote": "Cattle, not pets.", "author": "Randy Bias"},
    {"quote": "Ship small, ship often.", "author": "DevOps Proverb"},
    {"quote": "Hope is not a strategy.", "author": "Google SRE Book"},
    {"quote": "Everything fails all the time.", "author": "Werner Vogels"},
    {"quote": "You build it, you run it.", "author": "Werner Vogels"},
]


@app.route("/health")
def health():
    return jsonify({"status": "healthy", "service": "quotes-api"})


@app.route("/api/quote")
def random_quote():
    return jsonify(random.choice(QUOTES))


@app.route("/api/quotes")
def all_quotes():
    return jsonify(QUOTES)


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000)
