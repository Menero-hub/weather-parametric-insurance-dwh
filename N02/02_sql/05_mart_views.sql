/* ============================================================================
   IS237 - KHO DU LIEU (DATA WAREHOUSE) - NHOM N02 (PJICO THOI TIET)
   File: 05_mart_views.sql
   Muc dich: Tao 8 Data Mart Views trong schema mart phuc vu 4 nhom nguoi dung.
   Quy tac bat buoc:
     - KHONG dung SELECT *
     - Ten cot tieng Viet ro rang; moi View co chu thich nghiep vu va grain
     - Luy ke YTD tinh bang SUM() OVER trong View (khong luu trong Fact)
     - vw_DotNangNong tim chuoi ngay lien tiep bang SQL (gaps-and-islands)
     - vw_ThongKeNam thuc hien drill-across (tong hop rieng tung Fact truoc khi noi)
   ============================================================================ */

USE PJICO_DWH;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ============================================================================
   1. mart.vw_ChiTra (Data Mart: Boi thuong)
   Cau hoi nghiep vu: Hom nay phai chi bao nhieu, cho hop dong nao, vi su kien gi?
                      Da chi luy ke bao nhieu trong nam (YTD)?
   Grain: 1 su kien x 1 hop dong
   ============================================================================ */
IF OBJECT_ID(N'mart.vw_ChiTra', N'V') IS NOT NULL
    DROP VIEW mart.vw_ChiTra;
GO
CREATE VIEW mart.vw_ChiTra AS
SELECT
    f.PayoutEventId                              AS MaSuKien,
    l.LocationCode                               AS MaDiem,
    l.LocationName                               AS TenDiem,
    l.ProvinceName                               AS TinhThanh,
    l.ProvinceNamePrev                           AS TinhThanhTruocSapNhap,
    l.Region                                     AS VungMien,
    f.ContractNo_DD                              AS SoHopDong,
    c.CustomerName                               AS KhachHang,
    c.ProductType                                AS SanPham,
    ds.EventStartDate                            AS TuNgay,
    de.EventEndDate                              AS DenNgay,
    ds.EventStartYear                            AS Nam,
    ds.EventStartYearMonth                       AS NamThang,
    f.EventType                                  AS SuKien,
    f.EventDays                                  AS SoNgay,
    f.ConfirmedRain_mm                           AS LuongMuaXacNhan_mm,
    f.MaxTemp_C                                  AS TmaxCaoNhat_C,
    COALESCE(f.ConfirmedRain_mm, f.MaxTemp_C)    AS GiaTriXacNhan,
    t.TierName                                   AS MucChiTra,
    CAST(f.PayoutRate * 100.0 AS DECIMAL(5,2))   AS TyLe_pct,
    c.SumInsured_VND                             AS SoTienBaoHiem_VND,
    f.PayoutAmount_VND                           AS SoTienChiTra_VND,
    SUM(f.PayoutAmount_VND) OVER (
        PARTITION BY f.ContractNo_DD, ds.EventStartYear
        ORDER BY ds.EventStartDate, f.PayoutEventId
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    )                                            AS LuyKeNam_VND,
    f.Status                                     AS TrangThai,
    dd.DetectedDate                              AS NgayPhatHien,
    CASE WHEN f.ClosedDateKey = 19000101 THEN NULL ELSE dc.ClosedDate END AS NgayDongSuKien
FROM core.FactPayoutEvent f
JOIN core.DimContract c              ON c.ContractKey = f.ContractKey
JOIN core.DimLocation l              ON l.LocationKey = f.LocationKey
JOIN core.DimPayoutTier t            ON t.PayoutTierKey = f.PayoutTierKey
JOIN core.vDimDate_EventStart ds     ON ds.EventStartDateKey = f.EventStartDateKey
JOIN core.vDimDate_EventEnd de       ON de.EventEndDateKey = f.EventEndDateKey
JOIN core.vDimDate_Detected dd       ON dd.DetectedDateKey = f.DetectedDateKey
JOIN core.vDimDate_Closed dc         ON dc.ClosedDateKey = f.ClosedDateKey;
GO

/* ============================================================================
   2. mart.vw_MuaLon (Data Mart: Boi thuong & Phap che)
   Cau hoi nghiep vu: Ngay nao mua rat to? Hai nguon OM va NP co thong nhat khong?
   Grain: 1 ngay x 1 diem (xoay OM va NP thanh cot; KHONG cong luong mua giua nguon)
   ============================================================================ */
IF OBJECT_ID(N'mart.vw_MuaLon', N'V') IS NOT NULL
    DROP VIEW mart.vw_MuaLon;
GO
CREATE VIEW mart.vw_MuaLon AS
WITH PivotRain AS (
    SELECT
        d.FullDate                                                AS Ngay,
        d.YearNum                                                 AS Nam,
        d.MonthNum                                                AS Thang,
        d.YearMonth                                               AS NamThang,
        l.LocationCode                                            AS MaDiem,
        l.LocationName                                            AS TenDiem,
        l.ProvinceName                                            AS TinhThanh,
        MAX(CASE WHEN s.SourceCode = 'OM' THEN f.Precip_mm END)   AS Mua_OM_mm,
        MAX(CASE WHEN s.SourceCode = 'NP' THEN f.Precip_mm END)   AS Mua_NP_mm
    FROM core.FactWeatherDaily f
    JOIN core.DimDate d     ON d.DateKey = f.DateKey
    JOIN core.DimLocation l ON l.LocationKey = f.LocationKey
    JOIN core.DimSource s   ON s.SourceKey = f.SourceKey
    WHERE s.SourceCode IN ('OM','NP')
    GROUP BY d.FullDate, d.YearNum, d.MonthNum, d.YearMonth, l.LocationCode, l.LocationName, l.ProvinceName
)
SELECT
    Ngay,
    Nam,
    Thang,
    NamThang,
    MaDiem,
    TenDiem,
    TinhThanh,
    Mua_OM_mm,
    Mua_NP_mm,
    CASE
        WHEN Mua_OM_mm IS NOT NULL AND Mua_NP_mm IS NOT NULL
        THEN CASE WHEN Mua_OM_mm <= Mua_NP_mm THEN Mua_OM_mm ELSE Mua_NP_mm END
        ELSE NULL
    END AS LuongMuaXacNhan_mm,
    CASE
        WHEN Mua_OM_mm > 100.0 AND Mua_NP_mm > 100.0 THEN N'Kích hoạt'
        WHEN Mua_OM_mm > 100.0 OR  Mua_NP_mm > 100.0 THEN N'Cần thẩm định'
        ELSE N'Không kích hoạt'
    END AS TrangThaiDoiSoat,
    CASE
        WHEN COALESCE(Mua_OM_mm, 0) > 100.0 THEN N'Mưa rất to (>100 mm)'
        WHEN COALESCE(Mua_OM_mm, 0) >= 51.0 THEN N'Mưa to (51–100 mm)'
        WHEN COALESCE(Mua_OM_mm, 0) >= 16.0 THEN N'Mưa vừa (16–50 mm)'
        ELSE N'Mưa nhỏ / Không mưa'
    END AS PhanCapMua_OM
FROM PivotRain;
GO

/* ============================================================================
   3. mart.vw_DotNangNong (Data Mart: Boi thuong & Dinh phi)
   Cau hoi nghiep vu: Cac dot nang nong gay gat (>= 3 ngay lien tiep Tmax >= 37 C)
                      keo dai bao lau, Tmax cao nhat bao nhieu?
   Grain: 1 dot nang nong x 1 diem (su dung ky thuat Gaps-and-Islands trong SQL)
   ============================================================================ */
IF OBJECT_ID(N'mart.vw_DotNangNong', N'V') IS NOT NULL
    DROP VIEW mart.vw_DotNangNong;
GO
CREATE VIEW mart.vw_DotNangNong AS
WITH DailyTmax AS (
    SELECT
        d.FullDate                                              AS Ngay,
        d.YearNum                                               AS Nam,
        l.LocationCode                                          AS MaDiem,
        l.LocationName                                          AS TenDiem,
        l.ProvinceName                                          AS TinhThanh,
        l.IsStationRepresentative                               AS SanBayDaiDien,
        MAX(CASE WHEN s.SourceCode = 'METAR' THEN f.Tmax_C END) AS Tmax_METAR,
        MAX(CASE WHEN s.SourceCode = 'OM'    THEN f.Tmax_C END) AS Tmax_OM
    FROM core.FactWeatherDaily f
    JOIN core.DimDate d     ON d.DateKey = f.DateKey
    JOIN core.DimLocation l ON l.LocationKey = f.LocationKey
    JOIN core.DimSource s   ON s.SourceKey = f.SourceKey
    WHERE s.SourceCode IN ('METAR','OM')
    GROUP BY d.FullDate, d.YearNum, l.LocationCode, l.LocationName, l.ProvinceName, l.IsStationRepresentative
),
ResolvedTmax AS (
    SELECT
        Ngay, Nam, MaDiem, TenDiem, TinhThanh,
        CASE WHEN SanBayDaiDien = 1 AND Tmax_METAR IS NOT NULL THEN Tmax_METAR ELSE Tmax_OM END AS TmaxDung,
        CASE WHEN SanBayDaiDien = 1 AND Tmax_METAR IS NOT NULL THEN 'METAR' ELSE 'OM' END      AS NguonNhietDo
    FROM DailyTmax
),
HarshDays AS (
    SELECT
        Ngay, Nam, MaDiem, TenDiem, TinhThanh, TmaxDung, NguonNhietDo,
        DATEADD(DAY, -ROW_NUMBER() OVER (PARTITION BY MaDiem ORDER BY Ngay), Ngay) AS IslandKey
    FROM ResolvedTmax
    WHERE TmaxDung >= 37.0
),
Waves AS (
    SELECT
        MaDiem,
        MAX(TenDiem)                                    AS TenDiem,
        MAX(TinhThanh)                                  AS TinhThanh,
        YEAR(MIN(Ngay))                                 AS Nam,
        MIN(Ngay)                                       AS TuNgay,
        MAX(Ngay)                                       AS DenNgay,
        COUNT(*)                                        AS SoNgay,
        MAX(TmaxDung)                                   AS TmaxCaoNhat_C,
        MIN(NguonNhietDo)                               AS NguonNhietDo
    FROM HarshDays
    GROUP BY MaDiem, IslandKey
    HAVING COUNT(*) >= 3
)
SELECT
    w.MaDiem,
    w.TenDiem,
    w.TinhThanh,
    w.Nam,
    w.TuNgay,
    w.DenNgay,
    w.SoNgay,
    w.TmaxCaoNhat_C,
    w.NguonNhietDo,
    ISNULL(t.TierName, N'Không áp dụng')            AS MucChiTra,
    CAST(ISNULL(t.PayoutRate, 0) * 100 AS DECIMAL(5,2)) AS TyLeChiTra_pct,
    CASE WHEN w.DenNgay >= CAST(DATEADD(DAY, -1, DATEADD(HOUR, 7, SYSUTCDATETIME())) AS DATE)
         THEN N'Đang theo dõi'
         ELSE N'Đã kết thúc' END                    AS TrangThai
FROM Waves w
LEFT JOIN core.DimPayoutTier t
  ON t.ProductType = 'NANG'
 AND w.SoNgay >= t.LowerBound
 AND (t.UpperBound IS NULL OR w.SoNgay <= t.UpperBound);
GO

/* ============================================================================
   4. mart.vw_SoSanhNguon (Data Mart: Phap che & Giam sat du lieu)
   Cau hoi nghiep vu: Ba nguon lech nhau bao nhieu theo tung gio? Gio nao lech > 3 C?
                      So lieu lay tu tep nao, lo nao?
   Grain: 1 gio (VN) x 1 diem
   ============================================================================ */
IF OBJECT_ID(N'mart.vw_SoSanhNguon', N'V') IS NOT NULL
    DROP VIEW mart.vw_SoSanhNguon;
GO
CREATE VIEW mart.vw_SoSanhNguon AS
WITH HourlyPivot AS (
    SELECT
        d.FullDate                                                    AS Ngay,
        d.YearNum                                                     AS Nam,
        d.YearMonth                                                   AS NamThang,
        h.HourKey                                                     AS GioVN,
        h.HourLabel                                                   AS NhanGio,
        l.LocationCode                                                AS MaDiem,
        l.LocationName                                                AS TenDiem,
        MAX(CASE WHEN s.SourceCode = 'OM'    THEN f.Temperature_C END) AS Temp_OM_C,
        MAX(CASE WHEN s.SourceCode = 'METAR' THEN f.Temperature_C END) AS Temp_METAR_C,
        MAX(CASE WHEN s.SourceCode = 'NP'    THEN f.Temperature_C END) AS Temp_NP_C,
        MAX(CASE WHEN s.SourceCode = 'OM'    THEN f.Precip_mm     END) AS Mua_OM_mm,
        MAX(CASE WHEN s.SourceCode = 'NP'    THEN f.Precip_mm     END) AS Mua_NP_mm,
        MAX(CASE WHEN s.SourceCode = 'OM'    THEN f.BatchId_DD    END) AS BatchId_OM,
        MAX(CASE WHEN s.SourceCode = 'METAR' THEN f.BatchId_DD    END) AS BatchId_METAR,
        MAX(CASE WHEN s.SourceCode = 'NP'    THEN f.BatchId_DD    END) AS BatchId_NP
    FROM core.FactWeatherHourly f
    JOIN core.DimDate d     ON d.DateKey = f.DateKey
    JOIN core.DimHour h     ON h.HourKey = f.HourKey
    JOIN core.DimLocation l ON l.LocationKey = f.LocationKey
    JOIN core.DimSource s   ON s.SourceKey = f.SourceKey
    GROUP BY d.FullDate, d.YearNum, d.YearMonth, h.HourKey, h.HourLabel, l.LocationCode, l.LocationName
)
SELECT
    p.Ngay,
    p.Nam,
    p.NamThang,
    p.GioVN,
    p.NhanGio,
    p.MaDiem,
    p.TenDiem,
    p.Temp_OM_C,
    p.Temp_METAR_C,
    p.Temp_NP_C,
    CAST(p.Temp_OM_C - p.Temp_METAR_C AS DECIMAL(5,2)) AS Lech_OM_METAR_C,
    CAST(p.Temp_NP_C - p.Temp_METAR_C AS DECIMAL(5,2)) AS Lech_NP_METAR_C,
    CAST(p.Temp_OM_C - p.Temp_NP_C    AS DECIMAL(5,2)) AS Lech_OM_NP_C,
    CASE
        WHEN ABS(p.Temp_OM_C - p.Temp_METAR_C) > 3.0
          OR ABS(p.Temp_NP_C - p.Temp_METAR_C) > 3.0
          OR ABS(p.Temp_OM_C - p.Temp_NP_C)    > 3.0
        THEN 1 ELSE 0
    END AS CoLechTren3C,
    p.Mua_OM_mm,
    p.Mua_NP_mm,
    p.BatchId_OM,
    p.BatchId_METAR,
    p.BatchId_NP,
    (SELECT TOP (1) fl.FileName FROM etl.FileLog fl WHERE fl.BatchId = p.BatchId_OM    AND fl.SourceCode = 'OM') AS TepNguon_OM,
    (SELECT TOP (1) fl.FileName FROM etl.FileLog fl WHERE fl.BatchId = p.BatchId_METAR AND fl.SourceCode IN ('AWC','IEM')) AS TepNguon_METAR,
    (SELECT TOP (1) fl.FileName FROM etl.FileLog fl WHERE fl.BatchId = p.BatchId_NP    AND fl.SourceCode = 'NP') AS TepNguon_NP
FROM HourlyPivot p;
GO

/* ============================================================================
   5. mart.vw_ThongKeNam (Data Mart: Dinh phi - DRILL-ACROSS)
   Cau hoi nghiep vu: Moi nam, moi diem co bao nhieu ngay mua to, mua rat to,
                      ngay nang nong, gay gat va tong tien chi tra?
   Grain: 1 nam x 1 diem
   Luu y: Tong hop RIENG FactWeatherDaily va FactPayoutEvent roi moi FULL/LEFT JOIN
          qua 2 Conformed Dimensions (Nam, MaDiem) - KHONG noi truc tiep 2 Fact!
   ============================================================================ */
IF OBJECT_ID(N'mart.vw_ThongKeNam', N'V') IS NOT NULL
    DROP VIEW mart.vw_ThongKeNam;
GO
CREATE VIEW mart.vw_ThongKeNam AS
WITH WeatherByDay AS (
    SELECT
        d.YearNum       AS Nam,
        l.LocationCode  AS MaDiem,
        MAX(l.LocationName) AS TenDiem,
        d.FullDate      AS Ngay,
        MAX(CASE WHEN s.SourceCode = 'OM' THEN f.Precip_mm END) AS Rain_OM,
        CASE
            WHEN MAX(CAST(l.IsStationRepresentative AS INT)) = 1
                 AND MAX(CASE WHEN s.SourceCode = 'METAR' THEN f.Tmax_C END) IS NOT NULL
            THEN MAX(CASE WHEN s.SourceCode = 'METAR' THEN f.Tmax_C END)
            ELSE MAX(CASE WHEN s.SourceCode = 'OM' THEN f.Tmax_C END)
        END AS TmaxUsed
    FROM core.FactWeatherDaily f
    JOIN core.DimDate d     ON d.DateKey = f.DateKey
    JOIN core.DimLocation l ON l.LocationKey = f.LocationKey
    JOIN core.DimSource s   ON s.SourceKey = f.SourceKey
    GROUP BY d.YearNum, l.LocationCode, d.FullDate
),
AggWeather AS (
    SELECT
        Nam,
        MaDiem,
        MAX(TenDiem)                                                 AS TenDiem,
        COUNT(CASE WHEN Rain_OM >  50.0 THEN 1 END)                  AS NgayMuaTo,
        COUNT(CASE WHEN Rain_OM > 100.0 THEN 1 END)                  AS NgayMuaRatTo,
        COUNT(CASE WHEN TmaxUsed >= 35.0 THEN 1 END)                 AS NgayNangNong,
        COUNT(CASE WHEN TmaxUsed >= 37.0 THEN 1 END)                 AS NgayGayGat,
        COUNT(CASE WHEN TmaxUsed >= 39.0 THEN 1 END)                 AS NgayDacBietGayGat,
        CAST(AVG(TmaxUsed) AS DECIMAL(5,2))                          AS TmaxTrungBinh_C,
        CAST(SUM(Rain_OM)  AS DECIMAL(10,2))                         AS TongLuongMua_OM_mm
    FROM WeatherByDay
    GROUP BY Nam, MaDiem
),
AggPayout AS (
    SELECT
        ds.EventStartYear                      AS Nam,
        l.LocationCode                         AS MaDiem,
        MAX(l.LocationName)                    AS TenDiem,
        COUNT(CASE WHEN f.PayoutAmount_VND > 0 THEN 1 END) AS SoSuKienChiTra,
        SUM(f.PayoutAmount_VND)                AS TongTienChiTra_VND
    FROM core.FactPayoutEvent f
    JOIN core.vDimDate_EventStart ds ON ds.EventStartDateKey = f.EventStartDateKey
    JOIN core.DimLocation l          ON l.LocationKey = f.LocationKey
    GROUP BY ds.EventStartYear, l.LocationCode
)
SELECT
    COALESCE(w.Nam, p.Nam)                     AS Nam,
    COALESCE(w.MaDiem, p.MaDiem)               AS MaDiem,
    COALESCE(w.TenDiem, p.TenDiem)             AS TenDiem,
    ISNULL(w.NgayMuaTo, 0)                     AS NgayMuaTo,
    ISNULL(w.NgayMuaRatTo, 0)                  AS NgayMuaRatTo,
    ISNULL(w.NgayNangNong, 0)                  AS NgayNangNong,
    ISNULL(w.NgayGayGat, 0)                    AS NgayGayGat,
    ISNULL(w.NgayDacBietGayGat, 0)             AS NgayDacBietGayGat,
    w.TmaxTrungBinh_C                          AS TmaxTrungBinh_C,
    w.TongLuongMua_OM_mm                       AS TongLuongMua_OM_mm,
    ISNULL(p.SoSuKienChiTra, 0)                AS SoSuKienChiTra,
    ISNULL(p.TongTienChiTra_VND, 0)            AS TongTienChiTra_VND
FROM AggWeather w
FULL OUTER JOIN AggPayout p
  ON p.Nam = w.Nam AND p.MaDiem = w.MaDiem;
GO

/* ============================================================================
   6. mart.vw_BatThuongThang (Data Mart: Dinh phi)
   Cau hoi nghiep vu: Thang nay nong hon, mua nhieu hon trung binh cung thang
                      cua 5 nam truoc (2021-2025) bao nhieu?
   Grain: 1 nam x 1 thang x 1 diem
   ============================================================================ */
IF OBJECT_ID(N'mart.vw_BatThuongThang', N'V') IS NOT NULL
    DROP VIEW mart.vw_BatThuongThang;
GO
CREATE VIEW mart.vw_BatThuongThang AS
WITH MonthlyOM AS (
    SELECT
        d.YearNum                        AS Nam,
        d.MonthNum                       AS Thang,
        d.YearMonth                      AS NamThang,
        l.LocationCode                   AS MaDiem,
        MAX(l.LocationName)              AS TenDiem,
        CAST(AVG(f.Tmax_C) AS DECIMAL(5,2))    AS TmaxTB_Thang_C,
        CAST(SUM(f.Precip_mm) AS DECIMAL(9,2)) AS TongMua_Thang_mm,
        COUNT(*)                         AS SoNgayDuLieu
    FROM core.FactWeatherDaily f
    JOIN core.DimDate d     ON d.DateKey = f.DateKey
    JOIN core.DimLocation l ON l.LocationKey = f.LocationKey
    JOIN core.DimSource s   ON s.SourceKey = f.SourceKey
    WHERE s.SourceCode = 'OM'
    GROUP BY d.YearNum, d.MonthNum, d.YearMonth, l.LocationCode
),
Baseline5Y AS (
    SELECT
        Thang,
        MaDiem,
        CAST(AVG(TmaxTB_Thang_C)   AS DECIMAL(5,2)) AS TmaxTB_5Nam_C,
        CAST(AVG(TongMua_Thang_mm) AS DECIMAL(9,2)) AS TongMuaTB_5Nam_mm
    FROM MonthlyOM
    WHERE Nam BETWEEN 2021 AND 2025
    GROUP BY Thang, MaDiem
)
SELECT
    m.Nam,
    m.Thang,
    m.NamThang,
    m.MaDiem,
    m.TenDiem,
    m.SoNgayDuLieu,
    m.TmaxTB_Thang_C,
    b.TmaxTB_5Nam_C,
    CAST(m.TmaxTB_Thang_C - b.TmaxTB_5Nam_C AS DECIMAL(5,2))      AS ChenhLechTmax_C,
    m.TongMua_Thang_mm,
    b.TongMuaTB_5Nam_mm,
    CAST(m.TongMua_Thang_mm - b.TongMuaTB_5Nam_mm AS DECIMAL(9,2)) AS ChenhLechMua_mm
FROM MonthlyOM m
LEFT JOIN Baseline5Y b
  ON b.Thang = m.Thang AND b.MaDiem = m.MaDiem;
GO

/* ============================================================================
   7. mart.vw_ChatLuongDuLieu (Data Mart: Giam sat du lieu)
   Cau hoi nghiep vu: Moi nguon ve du 24 gio/ngay chua? Do tre bao nhieu gio?
                      Moi lo ETL chen, cap nhat, bo qua bao nhieu dong?
   Grain: 1 ngay x 1 diem x 1 nguon
   ============================================================================ */
IF OBJECT_ID(N'mart.vw_ChatLuongDuLieu', N'V') IS NOT NULL
    DROP VIEW mart.vw_ChatLuongDuLieu;
GO
CREATE VIEW mart.vw_ChatLuongDuLieu AS
SELECT
    d.FullDate                                                           AS NgayQuanTrac,
    d.YearNum                                                            AS Nam,
    d.YearMonth                                                          AS NamThang,
    l.LocationCode                                                       AS MaDiem,
    l.LocationName                                                       AS TenDiem,
    s.SourceCode                                                         AS MaNguon,
    s.SourceName                                                         AS TenNguon,
    COUNT(CASE WHEN f.Temperature_C IS NOT NULL THEN 1 END)              AS SoGioCoNhietDo,
    CAST(COUNT(CASE WHEN f.Temperature_C IS NOT NULL THEN 1 END) * 100.0 / 24.0 AS DECIMAL(5,2)) AS TyLeDayDu_pct,
    MAX(f.ObservationUtc)                                                AS GioDuLieuMoiNhatUtc,
    DATEDIFF(HOUR, MAX(f.ObservationUtc), SYSUTCDATETIME())              AS DoTreHienTai_Gio,
    MAX(dl.LoadDate)                                                     AS NgayNapMoiNhat,
    MAX(f.BatchId_DD)                                                    AS BatchIdMoiNhat,
    MAX(b.RowsInserted)                                                  AS LoMoiNhat_Chen,
    MAX(b.RowsUpdated)                                                   AS LoMoiNhat_CapNhat,
    MAX(b.RowsSkipped)                                                   AS LoMoiNhat_BoQua,
    MAX(b.RowsRejected)                                                  AS LoMoiNhat_Loai
FROM core.FactWeatherHourly f
JOIN core.DimDate d          ON d.DateKey = f.DateKey
JOIN core.vDimDate_Load dl   ON dl.LoadDateKey = f.LoadDateKey
JOIN core.DimLocation l      ON l.LocationKey = f.LocationKey
JOIN core.DimSource s        ON s.SourceKey = f.SourceKey
LEFT JOIN etl.BatchLog b     ON b.BatchId = f.BatchId_DD
GROUP BY d.FullDate, d.YearNum, d.YearMonth, l.LocationCode, l.LocationName, s.SourceCode, s.SourceName;
GO

/* ============================================================================
   8. mart.vw_ThoiTietHienTai (Data Mart: Giam sat du lieu / ODS-like view)
   Cau hoi nghiep vu: Thoi tiet moi nhat cua tung diem va tung nguon la gi?
   Grain: 1 diem x 1 nguon (gio quan trac moi nhat co so lieu)
   ============================================================================ */
IF OBJECT_ID(N'mart.vw_ThoiTietHienTai', N'V') IS NOT NULL
    DROP VIEW mart.vw_ThoiTietHienTai;
GO
CREATE VIEW mart.vw_ThoiTietHienTai AS
WITH LatestRow AS (
    SELECT
        l.LocationCode,
        f.SourceKey,
        f.DateKey,
        f.HourKey,
        f.Temperature_C,
        f.Dewpoint_C,
        f.Humidity_Pct,
        f.Precip_mm,
        f.WindSpeed_ms,
        f.ObservationUtc,
        f.UpdatedAt,
        ROW_NUMBER() OVER (
            PARTITION BY l.LocationCode, f.SourceKey
            ORDER BY f.ObservationUtc DESC
        ) AS rn
    FROM core.FactWeatherHourly f
    JOIN core.DimLocation l ON l.LocationKey = f.LocationKey
    WHERE f.Temperature_C IS NOT NULL
)
SELECT
    lc.LocationCode   AS MaDiem,
    lc.LocationName   AS TenDiem,
    lc.ProvinceName   AS TinhThanh,
    s.SourceCode      AS MaNguon,
    d.FullDate        AS NgayVN,
    h.HourLabel       AS GioVN,
    r.ObservationUtc  AS ThoiDiemUtc,
    r.Temperature_C   AS NhietDo_C,
    r.Dewpoint_C      AS DiemSuong_C,
    r.Humidity_Pct    AS DoAm_pct,
    r.Precip_mm       AS LuongMua_mm,
    r.WindSpeed_ms    AS TocDoGio_ms,
    r.UpdatedAt       AS CapNhatLucUtc
FROM LatestRow r
JOIN core.DimLocation lc ON lc.LocationCode = r.LocationCode AND lc.IsCurrent = 1
JOIN core.DimSource s    ON s.SourceKey = r.SourceKey
JOIN core.DimDate d      ON d.DateKey = r.DateKey
JOIN core.DimHour h      ON h.HourKey = r.HourKey
WHERE r.rn = 1;
GO

PRINT N'[05_mart_views.sql] Da tao du 8 Data Mart Views (schema mart) thanh cong.';
GO
