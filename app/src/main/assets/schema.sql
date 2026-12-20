CREATE TABLE currencies(
id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE CHECK(length(trim(name))>0),
minor_digits INTEGER NOT NULL CHECK(typeof(minor_digits)='integer') CHECK(minor_digits BETWEEN 0 AND 3),
is_base INTEGER NOT NULL DEFAULT 0 CHECK(is_base IN(0,1)));
CREATE UNIQUE INDEX one_base ON currencies(is_base) WHERE is_base=1;
CREATE TABLE exchange_rates(
currency_id INTEGER NOT NULL REFERENCES currencies(id),
rate_date TEXT NOT NULL CHECK(date(rate_date) IS rate_date),
rate_e6 INTEGER NOT NULL CHECK(typeof(rate_e6)='integer') CHECK(rate_e6>0),
PRIMARY KEY(currency_id,rate_date));
CREATE TABLE accounts(
id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE CHECK(length(trim(name))>0),
currency_id INTEGER NOT NULL REFERENCES currencies(id),
opening_minor INTEGER NOT NULL DEFAULT 0 CHECK(typeof(opening_minor)='integer'), active INTEGER NOT NULL DEFAULT 1 CHECK(active IN(0,1)));
CREATE TABLE categories(
id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE CHECK(length(trim(name))>0),
kind TEXT NOT NULL CHECK(kind IN('income','expense')),
default_budget_minor INTEGER CHECK(default_budget_minor IS NULL OR typeof(default_budget_minor)='integer') CHECK(default_budget_minor>=0), active INTEGER NOT NULL DEFAULT 1 CHECK(active IN(0,1)));
CREATE TABLE goals(
id INTEGER PRIMARY KEY, name TEXT NOT NULL CHECK(length(trim(name))>0),
currency_id INTEGER NOT NULL REFERENCES currencies(id),
target_minor INTEGER NOT NULL CHECK(typeof(target_minor)='integer') CHECK(target_minor>0),
start_date TEXT CHECK(date(start_date) IS start_date), due_date TEXT CHECK(date(due_date) IS due_date),
status TEXT NOT NULL DEFAULT 'active' CHECK(status IN('active','paused','done')),
CHECK(due_date>=start_date));
CREATE TABLE debts(
id INTEGER PRIMARY KEY, party TEXT NOT NULL CHECK(length(trim(party))>0),
direction TEXT NOT NULL CHECK(direction IN('payable','receivable')),
kind TEXT NOT NULL CHECK(kind IN('personal','loan','installment')),
currency_id INTEGER NOT NULL REFERENCES currencies(id),
principal_minor INTEGER NOT NULL CHECK(typeof(principal_minor)='integer') CHECK(principal_minor>0),
start_date TEXT NOT NULL CHECK(date(start_date) IS start_date), due_date TEXT CHECK(date(due_date) IS due_date),
CHECK(due_date>=start_date));
CREATE TABLE debt_installments(
debt_id INTEGER NOT NULL REFERENCES debts(id),
seq INTEGER NOT NULL CHECK(typeof(seq)='integer') CHECK(seq>0),
due_date TEXT NOT NULL CHECK(date(due_date) IS due_date),
principal_minor INTEGER NOT NULL CHECK(typeof(principal_minor)='integer') CHECK(principal_minor>0),
interest_minor INTEGER NOT NULL DEFAULT 0 CHECK(typeof(interest_minor)='integer') CHECK(interest_minor>=0),
PRIMARY KEY(debt_id,seq));
CREATE TABLE budgets(
period TEXT NOT NULL CHECK(date(period||'-01') IS period||'-01'),
category_id INTEGER NOT NULL REFERENCES categories(id),
amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer') CHECK(amount_minor>=0),
PRIMARY KEY(period,category_id));
CREATE TABLE transactions(
id INTEGER PRIMARY KEY,
uid TEXT NOT NULL UNIQUE CHECK(length(uid)>0),
tx_date TEXT NOT NULL CHECK(date(tx_date) IS tx_date),
type TEXT NOT NULL CHECK(type IN('income','expense','transfer','saving','goal_withdraw','debt_payment','debt_collection','loan_received')),
account_id INTEGER NOT NULL REFERENCES accounts(id),
to_account_id INTEGER REFERENCES accounts(id),
category_id INTEGER REFERENCES categories(id),
goal_id INTEGER REFERENCES goals(id),
debt_id INTEGER REFERENCES debts(id),
amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer') CHECK(amount_minor>0),
to_amount_minor INTEGER CHECK(to_amount_minor IS NULL OR typeof(to_amount_minor)='integer') CHECK(to_amount_minor>0),
rate_e6 INTEGER NOT NULL CHECK(typeof(rate_e6)='integer') CHECK(rate_e6>0),
base_minor INTEGER NOT NULL CHECK(typeof(base_minor)='integer') CHECK(base_minor>=0),
priority TEXT CHECK(priority IN('essential','optional','waste')),
note TEXT,
deleted_at TEXT,
CHECK((type='transfer')=(to_account_id IS NOT NULL)),
CHECK((type='transfer')=(to_amount_minor IS NOT NULL)),
CHECK(to_account_id IS NOT account_id),
CHECK(type NOT IN('income','expense') OR category_id IS NOT NULL),
CHECK(type IN('income','expense') OR category_id IS NULL),
CHECK((type IN('saving','goal_withdraw'))=(goal_id IS NOT NULL)),
CHECK(type NOT IN('debt_payment','debt_collection','loan_received') OR debt_id IS NOT NULL),
CHECK(type IN('debt_payment','debt_collection','loan_received','expense') OR debt_id IS NULL),
CHECK(priority IS NULL OR type='expense'));
CREATE INDEX tx_date_i ON transactions(tx_date);
CREATE INDEX tx_acc_i ON transactions(account_id);
CREATE INDEX tx_to_i ON transactions(to_account_id);
CREATE INDEX tx_goal_i ON transactions(goal_id);
CREATE INDEX tx_debt_i ON transactions(debt_id);
CREATE INDEX tx_cat_i ON transactions(category_id,tx_date);
CREATE TABLE tx_history(
id INTEGER PRIMARY KEY, changed_at TEXT NOT NULL DEFAULT(datetime('now')),
tx_id INTEGER NOT NULL, old_date TEXT, old_type TEXT, old_account INTEGER, old_to_account INTEGER,
old_category INTEGER, old_goal INTEGER, old_debt INTEGER, old_amount INTEGER, old_to_amount INTEGER,
old_rate INTEGER, old_base INTEGER, old_deleted_at TEXT);
CREATE TRIGGER tx_check_insert BEFORE INSERT ON transactions BEGIN
SELECT RAISE(ABORT,'no base currency') WHERE NOT EXISTS(SELECT 1 FROM currencies WHERE is_base=1);
SELECT RAISE(ABORT,'base rate must be 1') WHERE (SELECT c.is_base FROM currencies c WHERE c.id=(SELECT currency_id FROM accounts WHERE id=NEW.account_id))=1 AND NEW.rate_e6<>1000000;
SELECT RAISE(ABORT,'base amount mismatch') WHERE abs(NEW.base_minor - NEW.amount_minor*1.0*NEW.rate_e6/1000000/(CASE (SELECT c.minor_digits FROM currencies c WHERE c.id=(SELECT currency_id FROM accounts WHERE id=NEW.account_id)) WHEN 0 THEN 1.0 WHEN 1 THEN 10.0 WHEN 2 THEN 100.0 ELSE 1000.0 END)*(CASE (SELECT minor_digits FROM currencies WHERE is_base=1) WHEN 0 THEN 1.0 WHEN 1 THEN 10.0 WHEN 2 THEN 100.0 ELSE 1000.0 END))>1;
SELECT RAISE(ABORT,'same currency transfer amounts differ') WHERE NEW.type='transfer' AND (SELECT currency_id FROM accounts WHERE id=NEW.account_id)=(SELECT currency_id FROM accounts WHERE id=NEW.to_account_id) AND NEW.to_amount_minor<>NEW.amount_minor;
SELECT RAISE(ABORT,'category kind mismatch') WHERE NEW.category_id IS NOT NULL AND (SELECT kind FROM categories WHERE id=NEW.category_id)<>NEW.type;
SELECT RAISE(ABORT,'goal currency mismatch') WHERE NEW.goal_id IS NOT NULL AND (SELECT currency_id FROM goals WHERE id=NEW.goal_id)<>(SELECT currency_id FROM accounts WHERE id=NEW.account_id);
SELECT RAISE(ABORT,'debt currency mismatch') WHERE NEW.debt_id IS NOT NULL AND (SELECT currency_id FROM debts WHERE id=NEW.debt_id)<>(SELECT currency_id FROM accounts WHERE id=NEW.account_id);
SELECT RAISE(ABORT,'debt direction mismatch') WHERE NEW.type IN('debt_payment','loan_received') AND (SELECT direction FROM debts WHERE id=NEW.debt_id)<>'payable';
SELECT RAISE(ABORT,'debt direction mismatch') WHERE NEW.type='debt_collection' AND (SELECT direction FROM debts WHERE id=NEW.debt_id)<>'receivable';
SELECT RAISE(ABORT,'interest needs payable debt') WHERE NEW.type='expense' AND NEW.debt_id IS NOT NULL AND (SELECT direction FROM debts WHERE id=NEW.debt_id)<>'payable';
END;
CREATE TRIGGER tx_total_insert AFTER INSERT ON transactions BEGIN
SELECT RAISE(ABORT,'loan exceeds principal') WHERE NEW.debt_id IS NOT NULL AND (SELECT COALESCE(SUM(amount_minor),0) FROM transactions WHERE debt_id=NEW.debt_id AND type='loan_received' AND deleted_at IS NULL)>(SELECT principal_minor FROM debts WHERE id=NEW.debt_id);
SELECT RAISE(ABORT,'overpayment') WHERE NEW.debt_id IS NOT NULL AND (SELECT COALESCE(SUM(t.amount_minor),0) FROM transactions t JOIN debts d ON d.id=t.debt_id WHERE t.debt_id=NEW.debt_id AND t.deleted_at IS NULL AND t.type=CASE d.direction WHEN 'payable' THEN 'debt_payment' ELSE 'debt_collection' END)>(SELECT principal_minor FROM debts WHERE id=NEW.debt_id);
SELECT RAISE(ABORT,'goal balance negative') WHERE NEW.goal_id IS NOT NULL AND (SELECT COALESCE(SUM(CASE type WHEN 'saving' THEN amount_minor ELSE -amount_minor END),0) FROM transactions WHERE goal_id=NEW.goal_id AND deleted_at IS NULL)<0;
END;
CREATE TRIGGER tx_check_update BEFORE UPDATE ON transactions BEGIN
SELECT RAISE(ABORT,'no base currency') WHERE NOT EXISTS(SELECT 1 FROM currencies WHERE is_base=1);
SELECT RAISE(ABORT,'base rate must be 1') WHERE (SELECT c.is_base FROM currencies c WHERE c.id=(SELECT currency_id FROM accounts WHERE id=NEW.account_id))=1 AND NEW.rate_e6<>1000000;
SELECT RAISE(ABORT,'base amount mismatch') WHERE abs(NEW.base_minor - NEW.amount_minor*1.0*NEW.rate_e6/1000000/(CASE (SELECT c.minor_digits FROM currencies c WHERE c.id=(SELECT currency_id FROM accounts WHERE id=NEW.account_id)) WHEN 0 THEN 1.0 WHEN 1 THEN 10.0 WHEN 2 THEN 100.0 ELSE 1000.0 END)*(CASE (SELECT minor_digits FROM currencies WHERE is_base=1) WHEN 0 THEN 1.0 WHEN 1 THEN 10.0 WHEN 2 THEN 100.0 ELSE 1000.0 END))>1;
SELECT RAISE(ABORT,'same currency transfer amounts differ') WHERE NEW.type='transfer' AND (SELECT currency_id FROM accounts WHERE id=NEW.account_id)=(SELECT currency_id FROM accounts WHERE id=NEW.to_account_id) AND NEW.to_amount_minor<>NEW.amount_minor;
SELECT RAISE(ABORT,'category kind mismatch') WHERE NEW.category_id IS NOT NULL AND (SELECT kind FROM categories WHERE id=NEW.category_id)<>NEW.type;
SELECT RAISE(ABORT,'goal currency mismatch') WHERE NEW.goal_id IS NOT NULL AND (SELECT currency_id FROM goals WHERE id=NEW.goal_id)<>(SELECT currency_id FROM accounts WHERE id=NEW.account_id);
SELECT RAISE(ABORT,'debt currency mismatch') WHERE NEW.debt_id IS NOT NULL AND (SELECT currency_id FROM debts WHERE id=NEW.debt_id)<>(SELECT currency_id FROM accounts WHERE id=NEW.account_id);
SELECT RAISE(ABORT,'debt direction mismatch') WHERE NEW.type IN('debt_payment','loan_received') AND (SELECT direction FROM debts WHERE id=NEW.debt_id)<>'payable';
SELECT RAISE(ABORT,'debt direction mismatch') WHERE NEW.type='debt_collection' AND (SELECT direction FROM debts WHERE id=NEW.debt_id)<>'receivable';
SELECT RAISE(ABORT,'interest needs payable debt') WHERE NEW.type='expense' AND NEW.debt_id IS NOT NULL AND (SELECT direction FROM debts WHERE id=NEW.debt_id)<>'payable';
END;
CREATE TRIGGER tx_total_update AFTER UPDATE ON transactions BEGIN
SELECT RAISE(ABORT,'loan exceeds principal') WHERE NEW.debt_id IS NOT NULL AND (SELECT COALESCE(SUM(amount_minor),0) FROM transactions WHERE debt_id=NEW.debt_id AND type='loan_received' AND deleted_at IS NULL)>(SELECT principal_minor FROM debts WHERE id=NEW.debt_id);
SELECT RAISE(ABORT,'overpayment') WHERE NEW.debt_id IS NOT NULL AND (SELECT COALESCE(SUM(t.amount_minor),0) FROM transactions t JOIN debts d ON d.id=t.debt_id WHERE t.debt_id=NEW.debt_id AND t.deleted_at IS NULL AND t.type=CASE d.direction WHEN 'payable' THEN 'debt_payment' ELSE 'debt_collection' END)>(SELECT principal_minor FROM debts WHERE id=NEW.debt_id);
SELECT RAISE(ABORT,'goal balance negative') WHERE NEW.goal_id IS NOT NULL AND (SELECT COALESCE(SUM(CASE type WHEN 'saving' THEN amount_minor ELSE -amount_minor END),0) FROM transactions WHERE goal_id=NEW.goal_id AND deleted_at IS NULL)<0;
END;
CREATE TRIGGER tx_total_old AFTER UPDATE ON transactions BEGIN
SELECT RAISE(ABORT,'goal balance negative') WHERE OLD.goal_id IS NOT NULL AND (SELECT COALESCE(SUM(CASE type WHEN 'saving' THEN amount_minor ELSE -amount_minor END),0) FROM transactions WHERE goal_id=OLD.goal_id AND deleted_at IS NULL)<0;
END;
CREATE TRIGGER tx_no_delete BEFORE DELETE ON transactions BEGIN
SELECT RAISE(ABORT,'use deleted_at instead of delete') WHERE 1;
END;
CREATE TRIGGER tx_identity BEFORE UPDATE OF id,uid ON transactions BEGIN
SELECT RAISE(ABORT,'identity is fixed') WHERE NEW.id<>OLD.id OR NEW.uid<>OLD.uid;
END;
CREATE TRIGGER tx_log AFTER UPDATE ON transactions BEGIN
INSERT INTO tx_history(tx_id,old_date,old_type,old_account,old_to_account,old_category,old_goal,old_debt,old_amount,old_to_amount,old_rate,old_base,old_deleted_at)
VALUES(OLD.id,OLD.tx_date,OLD.type,OLD.account_id,OLD.to_account_id,OLD.category_id,OLD.goal_id,OLD.debt_id,OLD.amount_minor,OLD.to_amount_minor,OLD.rate_e6,OLD.base_minor,OLD.deleted_at);
END;
CREATE TRIGGER history_no_update BEFORE UPDATE ON tx_history BEGIN
SELECT RAISE(ABORT,'history is read only') WHERE 1;
END;
CREATE TRIGGER history_no_delete BEFORE DELETE ON tx_history BEGIN
SELECT RAISE(ABORT,'history is read only') WHERE 1;
END;
CREATE TRIGGER cur_freeze BEFORE UPDATE OF minor_digits,is_base ON currencies BEGIN
SELECT RAISE(ABORT,'currency is in use') WHERE (NEW.minor_digits<>OLD.minor_digits OR NEW.is_base<>OLD.is_base) AND (EXISTS(SELECT 1 FROM accounts) OR EXISTS(SELECT 1 FROM goals) OR EXISTS(SELECT 1 FROM debts));
END;
CREATE TRIGGER acc_freeze BEFORE UPDATE OF currency_id ON accounts BEGIN
SELECT RAISE(ABORT,'account currency is in use') WHERE NEW.currency_id<>OLD.currency_id AND EXISTS(SELECT 1 FROM transactions WHERE account_id=OLD.id OR to_account_id=OLD.id);
END;
CREATE TRIGGER cat_freeze BEFORE UPDATE OF kind ON categories BEGIN
SELECT RAISE(ABORT,'category kind is in use') WHERE NEW.kind<>OLD.kind AND (EXISTS(SELECT 1 FROM transactions WHERE category_id=OLD.id) OR EXISTS(SELECT 1 FROM budgets WHERE category_id=OLD.id));
END;
CREATE TRIGGER goal_freeze BEFORE UPDATE OF currency_id ON goals BEGIN
SELECT RAISE(ABORT,'goal currency is in use') WHERE NEW.currency_id<>OLD.currency_id AND EXISTS(SELECT 1 FROM transactions WHERE goal_id=OLD.id);
END;
CREATE TRIGGER debt_freeze BEFORE UPDATE OF currency_id,direction ON debts BEGIN
SELECT RAISE(ABORT,'debt is in use') WHERE (NEW.currency_id<>OLD.currency_id OR NEW.direction<>OLD.direction) AND EXISTS(SELECT 1 FROM transactions WHERE debt_id=OLD.id);
END;
CREATE TRIGGER debt_principal BEFORE UPDATE OF principal_minor ON debts BEGIN
SELECT RAISE(ABORT,'principal below paid') WHERE NEW.principal_minor<(SELECT COALESCE(SUM(t.amount_minor),0) FROM transactions t JOIN debts d ON d.id=t.debt_id WHERE t.debt_id=OLD.id AND t.deleted_at IS NULL AND t.type=CASE d.direction WHEN 'payable' THEN 'debt_payment' ELSE 'debt_collection' END);
SELECT RAISE(ABORT,'principal below received') WHERE NEW.principal_minor<(SELECT COALESCE(SUM(amount_minor),0) FROM transactions WHERE debt_id=OLD.id AND type='loan_received' AND deleted_at IS NULL);
SELECT RAISE(ABORT,'principal below installments') WHERE NEW.principal_minor<(SELECT COALESCE(SUM(principal_minor),0) FROM debt_installments WHERE debt_id=OLD.id);
END;
CREATE TRIGGER tx_inactive BEFORE INSERT ON transactions BEGIN
SELECT RAISE(ABORT,'account or category is inactive') WHERE EXISTS(SELECT 1 FROM accounts WHERE id IN(NEW.account_id,NEW.to_account_id) AND active=0) OR EXISTS(SELECT 1 FROM categories WHERE id=NEW.category_id AND active=0);
END;
CREATE TRIGGER budget_kind_insert BEFORE INSERT ON budgets BEGIN
SELECT RAISE(ABORT,'budget needs expense category') WHERE (SELECT kind FROM categories WHERE id=NEW.category_id)<>'expense';
END;
CREATE TRIGGER inst_total_insert AFTER INSERT ON debt_installments BEGIN
SELECT RAISE(ABORT,'installments exceed principal') WHERE (SELECT SUM(principal_minor) FROM debt_installments WHERE debt_id=NEW.debt_id)>(SELECT principal_minor FROM debts WHERE id=NEW.debt_id);
END;
CREATE TRIGGER budget_kind_update BEFORE UPDATE ON budgets BEGIN
SELECT RAISE(ABORT,'budget needs expense category') WHERE (SELECT kind FROM categories WHERE id=NEW.category_id)<>'expense';
END;
CREATE TRIGGER inst_total_update AFTER UPDATE ON debt_installments BEGIN
SELECT RAISE(ABORT,'installments exceed principal') WHERE (SELECT SUM(principal_minor) FROM debt_installments WHERE debt_id=NEW.debt_id)>(SELECT principal_minor FROM debts WHERE id=NEW.debt_id);
END;
CREATE VIEW live_tx AS SELECT * FROM transactions WHERE deleted_at IS NULL;
CREATE VIEW account_balances AS
SELECT a.id, a.name, a.currency_id, a.opening_minor
+ COALESCE((SELECT SUM(CASE WHEN type IN('income','goal_withdraw','debt_collection','loan_received') THEN amount_minor ELSE -amount_minor END) FROM live_tx WHERE account_id=a.id),0)
+ COALESCE((SELECT SUM(to_amount_minor) FROM live_tx WHERE to_account_id=a.id),0) AS balance_minor
FROM accounts a;
CREATE VIEW goal_progress AS
SELECT g.id, g.name, g.currency_id, g.target_minor,
COALESCE((SELECT SUM(CASE type WHEN 'saving' THEN amount_minor ELSE -amount_minor END) FROM live_tx WHERE goal_id=g.id),0) AS saved_minor
FROM goals g;
CREATE VIEW debt_status AS
SELECT d.id, d.party, d.direction, d.currency_id, d.principal_minor, x.paid_minor,
d.principal_minor-x.paid_minor AS remaining_minor,
CASE WHEN d.principal_minor<=x.paid_minor THEN 'paid'
WHEN d.due_date<date('now','localtime')
OR COALESCE((SELECT SUM(principal_minor) FROM debt_installments WHERE debt_id=d.id AND due_date<date('now','localtime')),0)>x.paid_minor THEN 'late'
ELSE 'open' END AS status
FROM debts d JOIN (
SELECT d2.id, COALESCE(SUM(t.amount_minor),0) AS paid_minor FROM debts d2
LEFT JOIN live_tx t ON t.debt_id=d2.id AND t.type=CASE d2.direction WHEN 'payable' THEN 'debt_payment' ELSE 'debt_collection' END
GROUP BY d2.id) x ON x.id=d.id;
CREATE VIEW monthly_totals AS
SELECT substr(tx_date,1,7) AS period, type, category_id, SUM(base_minor) AS base_minor, COUNT(*) AS n
FROM live_tx WHERE type IN('income','expense') GROUP BY 1,2,3;
CREATE VIEW budget_status AS
SELECT b.period, b.category_id, b.amount_minor AS budget_minor, COALESCE(m.base_minor,0) AS spent_minor
FROM budgets b LEFT JOIN monthly_totals m ON m.period=b.period AND m.category_id=b.category_id AND m.type='expense';
