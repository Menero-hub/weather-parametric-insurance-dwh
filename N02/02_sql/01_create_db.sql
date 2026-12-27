/* ============================================================================
   IS237 - KHO DU LIEU (DATA WAREHOUSE) - NHOM N02 (PJICO THOI TIET)
   File: 01_create_db.sql
   Muc dich: Tao CSDL PJICO_DWH va 4 schema: stg, core, etl, mart
   He quan tri: Microsoft SQL Server Express
   ============================================================================ */

USE master;
GO

IF NOT EXISTS (SELECT 1 FROM sys.databases WHERE name = N'PJICO_DWH')
BEGIN
    CREATE DATABASE PJICO_DWH
    COLLATE Vietnamese_CI_AS;
END
GO

USE PJICO_DWH;
GO

-- Schema stg: vung dem, giu du lieu tho doc tu tep nguon truoc khi lam sach va nap vao core
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'stg')
    EXEC(N'CREATE SCHEMA stg');
GO

-- Schema core: chua cac bang Dimension, Fact va role-playing Views
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'core')
    EXEC(N'CREATE SCHEMA core');
GO

-- Schema etl: chua cac bang dieu khien ETL (FileLog, BatchLog, Watermark, RejectLog) va thu tuc nap
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'etl')
    EXEC(N'CREATE SCHEMA etl');
GO

-- Schema mart: chua 8 Data Mart Views phuc vu 4 nhom nguoi dung PJICO
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'mart')
    EXEC(N'CREATE SCHEMA mart');
GO

PRINT N'[01_create_db.sql] Da tao CSDL PJICO_DWH va 4 schema (stg, core, etl, mart) thanh cong.';
GO
