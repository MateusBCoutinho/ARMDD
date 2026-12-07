USE [$(StageDB)];
GO
CREATE OR ALTER FUNCTION etl.Clean(@s nvarchar(4000)) RETURNS nvarchar(4000) AS
BEGIN
 SET @s=LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(@s,CHAR(9),' '),CHAR(13),' '),CHAR(10),' ')));
 WHILE CHARINDEX('  ',@s)>0 SET @s=REPLACE(@s,'  ',' ');
 RETURN NULLIF(@s,'');
END;
GO
CREATE OR ALTER FUNCTION etl.Token(@s nvarchar(4000)) RETURNS nvarchar(4000) AS
BEGIN
 SET @s=UPPER(etl.Clean(@s));
 SET @s=TRANSLATE(@s,N'ÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇ',N'AAAAAEEEEIIIIOOOOOUUUUC');
 DECLARE @i int=1,@r nvarchar(4000)=N'',@c nchar(1);
 WHILE @i<=LEN(@s) BEGIN
  SET @c=SUBSTRING(@s,@i,1);
  IF @c COLLATE Latin1_General_100_BIN2 LIKE '[A-Z0-9]' SET @r+=@c;
  SET @i+=1;
 END;
 RETURN NULLIF(@r,'');
END;
GO
CREATE OR ALTER FUNCTION etl.Similarity(@a nvarchar(200),@b nvarchar(200)) RETURNS decimal(5,4) AS
BEGIN
 IF @a IS NULL OR @b IS NULL RETURN 0;
 DECLARE @la int=LEN(@a),@lb int=LEN(@b),@i int=1,@j int,@v int,@diag int,@old int;
 IF @la=0 OR @lb=0 RETURN 0;
 IF @a=@b RETURN 1;
 DECLARE @d TABLE(j int PRIMARY KEY,v int);
 SET @j=0; WHILE @j<=@lb BEGIN INSERT @d VALUES(@j,@j); SET @j+=1; END;
 WHILE @i<=@la BEGIN
  SET @diag=@i-1; UPDATE @d SET v=@i WHERE j=0; SET @j=1;
  WHILE @j<=@lb BEGIN
   SELECT @old=v FROM @d WHERE j=@j;
   SELECT @v=MIN(x) FROM (VALUES(@old+1),((SELECT v FROM @d WHERE j=@j-1)+1),(@diag+CASE WHEN SUBSTRING(@a,@i,1)=SUBSTRING(@b,@j,1) THEN 0 ELSE 1 END)) a(x);
   UPDATE @d SET v=@v WHERE j=@j; SET @diag=@old; SET @j+=1;
  END; SET @i+=1;
 END;
 RETURN 1.0-CONVERT(decimal(10,4),@v)/CASE WHEN @la>@lb THEN @la ELSE @lb END;
END;
GO
CREATE OR ALTER PROCEDURE etl.BeginBatch AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF EXISTS(SELECT 1 FROM etl.Batch WHERE Status='RUNNING') THROW 51001,'Existe uma execucao RUNNING. Resolver antes de iniciar outra.',1;
 DECLARE @c nvarchar(max)=(SELECT Config FROM etl.Settings WHERE Id=1);
 INSERT etl.Batch(SourceSystem,StartedAt,SourceCutoff,Status,RuleVersion,ConfigHash)
 VALUES(CONVERT(smallint,JSON_VALUE(@c,'$.SourceSystemId')),SYSUTCDATETIME(),CONVERT(datetime2(7),JSON_VALUE(@c,'$.RuntimeCutoff')),'RUNNING',JSON_VALUE(@c,'$.RuleVersion'),CONVERT(binary(32),JSON_VALUE(@c,'$.RuntimeConfigHash'),2));
END;
GO
