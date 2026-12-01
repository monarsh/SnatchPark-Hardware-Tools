@ECHO OFF
REM Runs the bash script with Git Bash. Install Git for Windows first.
CD /D "%~dp0"

SET "BASH="
IF EXIST "%ProgramFiles%\Git\bin\bash.exe" SET "BASH=%ProgramFiles%\Git\bin\bash.exe"
IF NOT DEFINED BASH IF EXIST "%LocalAppData%\Programs\Git\bin\bash.exe" SET "BASH=%LocalAppData%\Programs\Git\bin\bash.exe"
IF NOT DEFINED BASH (
	ECHO Git Bash not found. Install Git for Windows: https://git-scm.com/download/win
	PAUSE
	EXIT /B 1
)

"%BASH%" SnatchPark_Mainboard_Gated_LPR_Pole_Internal_Config_Generator.sh %*
