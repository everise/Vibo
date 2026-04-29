/**
 * 兼容层：把 node:sqlite (Node 22.5+ experimental) 转换为 better-sqlite3。
 * 仅暴露当前代码用到的 API：构造 / prepare / close。
 */
import Database, { type Database as BetterDatabase, type Options } from 'better-sqlite3';

export interface DatabaseSyncOptions {
  readOnly?: boolean;
}

export class DatabaseSync {
  private readonly db: BetterDatabase;

  constructor(path: string, options: DatabaseSyncOptions = {}) {
    const opts: Options = {
      readonly: options.readOnly ?? false,
      fileMustExist: false,
    };
    this.db = new Database(path, opts);
  }

  prepare(sql: string) {
    return this.db.prepare(sql);
  }

  exec(sql: string): void {
    this.db.exec(sql);
  }

  close(): void {
    this.db.close();
  }
}
