*==============================================================================
* Outstanding_checks.do  -  checks still open after the round-2 reviewer report
*
* WHAT WAS WRONG WITH THE FIRST VERSION
*   It was written without the data and used names that do not exist in your
*   pooled file (unionstat, svy, age, age2, edu3, wealth3, relig3, child, early,
*   zone ...).  The first line after svyset therefore stopped with r(111).
*   Everything below uses the variable names that are actually in
*   gdhs_pooled.dta (see 01_build.do, _make_dummies.do and the 07/08 logs):
*
*   attend      outcome 0/1                   wave       survey year
*   period3     1=1993-98 2=2003-08 3=2014-22 agegrp     1=15-19 2=20-24
*   urban       0/1                           zone3      1 coastal 2 middle 3 north
*   ${WQ}       wealth (wq3 or wq_pca)        relig4     1 Christian 2 Muslim 3 trad
*   educ3       0 none 1 primary 2 secondary+ has_child, early_mar, cohab  0/1
*   mstat       0 never married 1 married/cohabiting 2 formerly married
*   insamp      married women 15-24 with outcome observed (analysis sample)
*   ins1524     ALL women 15-24 with outcome observed (comparison groups)
*   cc          complete cases for the full model (subset of insamp)
*   hv121_raw   raw attendance code           v012       age in years
*   hv122/hv108 level / years of education (merged from the PR files below)
*
* HOW TO RUN
*   1. do "$DO/00_master.do"   (sets the globals; you have done this already)
*   2. do "$DO/Outstanding_checks.do"
*   3. Send me  $LOG/Outstanding_checks.log
*
* DESIGN NOTES
*   * Subsets are taken with  svy, subpop(...)  and never with  keep , so the
*     design degrees of freedom are not distorted.
*   * Every block is wrapped in  capture noisily  so one failure cannot stop the
*     rest, and  capture restore  follows blocks that use  preserve .
*   * Blocks are labelled with the reviewer item they answer (the yellow
*     highlights in Response_to_Reviewer_Round2.docx).
*==============================================================================
version 16.0
if "$ROOT"=="" {
    di as err "Run 00_master.do first"
    exit 198
}
capture log close LOC
log using "$LOG/Outstanding_checks.log", replace text name(LOC)

*------------------------------------------------------------------------------
* 0. Load, add the extra raw variables (hv122, hv108, hv103, v213, v008, b3_01)
*    The merged file is saved once ($OUT/gdhs_pooled_extra.dta) and reused.
*------------------------------------------------------------------------------
capture confirm file "$OUT/gdhs_pooled_extra.dta"
if _rc {
    tempfile extra irx
    local first 1
    foreach y of global WAVES {
        use "${RAW}/${IR_`y'}.dta", clear
        foreach v in v213 v008 b3_01 {
            capture confirm variable `v'
            if _rc gen double `v' = .
        }
        gen long hv001 = v001
        gen long hv002 = v002
        gen int  hvidx = v003
        keep caseid hv001 hv002 hvidx v213 v008 b3_01
        save `irx', replace
        use "${RAW}/${PR_`y'}.dta", clear
        foreach v in hv122 hv108 hv109 hv110 hv121 hv103 hv104 {
            capture confirm variable `v'
            if _rc gen double `v' = .
        }
        keep if hv104==2
        keep hv001 hv002 hvidx hv122 hv108 hv109 hv103
        merge 1:1 hv001 hv002 hvidx using `irx', keep(match) nogen
        gen int wave = `y'
        if `first' {
            save `extra', replace
            local first 0
        }
        else {
            append using `extra'
            save `extra', replace
        }
    }
    use "$OUT/gdhs_pooled.dta", clear
    merge 1:1 caseid wave using `extra', keep(master match) nogen
    save "$OUT/gdhs_pooled_extra.dta", replace
}
use "$OUT/gdhs_pooled_extra.dta", clear

* --- stop early, with a clear message, if a variable the blocks need is missing
local need attend wave period3 agegrp urban zone3 relig4 educ3 has_child ///
    early_mar cohab mstat insamp ins1524 cc tgt wt psu strata v012 hv121_raw ///
    attend_cur hv122 hv108 int_month ${WQ}
local bad 0
foreach v of local need {
    capture confirm variable `v'
    if _rc {
        di as err "MISSING VARIABLE: `v'   (edit the name in this do-file)"
        local bad 1
    }
}
if `bad' {
    log close LOC
    exit 111
}
foreach p in firthlogit fairlie oaxaca {
    capture which `p'
    if _rc di as err "Package `p' not installed:  ssc install `p'"
}

svyset psu [pweight=wt], strata(strata) singleunit(centered)
replace cc = 0 if missing($WQ)
do "$DO/_make_dummies.do"       // creates age20_24 rural z_mid z_north ed_sec wqd* rel_* child
                                // late per2 per3 w1998..w2022 and globals FX WD WQD RELD PD
local X2 i.agegrp i.urban i.zone3 i.${WQ} i.relig4
local X3 `X2' i.educ3 i.has_child i.early_mar i.cohab

* never-married comparison variables (used by blocks 2 and 3)
gen byte union_st = mstat if inlist(mstat,0,1)
gen byte nm_cc = ins1524 & !missing(union_st,agegrp,urban,zone3,${WQ},relig4)
gen byte period2 = 1 if wave<=2008
replace  period2 = 2 if wave>=2014
gen byte ageband = 1 if inrange(v012,15,17)
replace  ageband = 2 if inrange(v012,18,19)
replace  ageband = 3 if inrange(v012,20,22)
replace  ageband = 4 if inrange(v012,23,24)
label define ab 1 "15-17" 2 "18-19" 3 "20-22" 4 "23-24"
label values ageband ab
di _n as txt "Analysis sample: " _c
count if cc
di as txt "Attenders in the analysis sample: " _c
count if cc & attend==1

*==============================================================================
* BLOCK 1  (yellow item 1a)  2022 vs 1993 with 1993 as the REFERENCE category
*==============================================================================
capture noisily {
    di _n "=== B1a. Attenders by education, each survey (sparse-cell report) ==="
    tab wave educ3 if insamp & attend==1, row
    tab wave educ3 if insamp, row
    di _n "=== B1b. M3, 1993 as reference: the 2022 coefficient IS the 2022-vs-1993 OR ==="
    svy, subpop(cc): logit attend ib1993.wave `X3'
    lincom 2022.wave, or
    lincom 2022.wave-1998.wave, or
    di _n "=== B1c. Unadjusted check (should reproduce 3.04) ==="
    svy, subpop(insamp): logit attend ib1993.wave, or
    di _n "=== B1d. Reference changed to 2022: 1993 coefficient must be the exact inverse ==="
    svy, subpop(cc): logit attend ib2022.wave `X3', or
    di _n "=== B1e. Quasi-separation, 1993-98 only: education 'none' has no events ==="
    capture noisily logit attend `X3' if cc & wave<=1998
    di _n "=== B1f. Firth, all surveys, 1993 as reference (unweighted) ==="
    capture noisily firthlogit attend $WD $FX if cc, or
}
capture restore

*==============================================================================
* BLOCK 2  (yellow items 1b, 1c, 1f)  never-married comparison: ratio scale,
*          risk difference, age-specific, n and events for Table A10
*==============================================================================
capture noisily {
    di _n "=== B2a. n and events for Table A10 ==="
    di "All surveys (1993-2022), nm_cc:"
    count if nm_cc
    count if nm_cc & attend==1
    di "2008-2022 series, nm_cc:"
    count if nm_cc & wave>=2008
    count if nm_cc & wave>=2008 & attend==1
    di "by union status, 2008-2022:"
    tab union_st attend if nm_cc & wave>=2008, row
    tab union_st attend if nm_cc, row

    di _n "=== B2b. Ratio scale (Poisson, design-based SEs): 2008-22 series, 2022 vs 2008-14 ==="
    svy, subpop(if nm_cc & wave>=2008): poisson attend i.union_st##i.w2022 ///
        i.agegrp i.urban i.zone3 i.${WQ} i.relig4, irr
    di _n "=== B2c. Ratio scale: 2014-22 vs 1993-2008 ==="
    svy, subpop(nm_cc): poisson attend i.union_st##i.period2 ///
        i.agegrp i.urban i.zone3 i.${WQ} i.relig4, irr
    di _n "=== B2d. Risk-difference scale (linear probability, design-based SEs) ==="
    svy, subpop(if nm_cc & wave>=2008): regress attend i.union_st##i.w2022 ///
        i.agegrp i.urban i.zone3 i.${WQ} i.relig4
    svy, subpop(nm_cc): regress attend i.union_st##i.period2 ///
        i.agegrp i.urban i.zone3 i.${WQ} i.relig4

    di _n "=== B2e. Age-specific: women aged 20-24 only (2008-22 and all surveys) ==="
    svy, subpop(if nm_cc & agegrp==2 & wave>=2008): poisson attend i.union_st##i.w2022 ///
        i.urban i.zone3 i.${WQ} i.relig4, irr
    svy, subpop(if nm_cc & agegrp==2): poisson attend i.union_st##i.period2 ///
        i.urban i.zone3 i.${WQ} i.relig4, irr
    svy, subpop(if nm_cc & agegrp==2 & wave>=2008): regress attend i.union_st##i.w2022 ///
        i.urban i.zone3 i.${WQ} i.relig4
    di _n "=== B2f. Finer age bands (15-17, 18-19, 20-22, 23-24) in place of the 2-group age ==="
    tab ageband union_st if nm_cc & wave>=2008
    svy, subpop(if nm_cc & wave>=2008 & !missing(ageband)): poisson attend i.union_st##i.w2022 ///
        i.ageband i.urban i.zone3 i.${WQ} i.relig4, irr
    svy, subpop(if nm_cc & wave>=2008 & !missing(ageband)): logit attend i.union_st##i.w2022 ///
        i.ageband i.urban i.zone3 i.${WQ} i.relig4, or
    di _n "=== B2g. Weighted attendance by union status, age group and survey (2008-22) ==="
    svy, subpop(if nm_cc & wave>=2008): proportion attend, over(union_st agegrp w2022)
}
capture restore

*==============================================================================
* BLOCK 3  (yellow item 1d)  never-married attendance in 2014 vs published GDHS
*==============================================================================
capture noisily {
    di _n "=== B3a. Never-married women, weighted attendance by survey and age group ==="
    svy, subpop(if ins1524 & mstat==0 & wave>=2003): proportion attend, over(wave agegrp)
    di _n "=== B3b. Same, 'currently attending' only (hv121==1), where the code exists ==="
    svy, subpop(if ins1524 & mstat==0 & wave>=2003): proportion attend_cur, over(wave agegrp)
    di _n "=== B3c. Raw codes, never-married 15-24 ==="
    tab hv121_raw wave if ins1524 & mstat==0 & wave>=2003, col missing
    di _n "=== B3d. Interview month, never-married, 2008 vs 2014 vs 2022 ==="
    tab int_month wave if ins1524 & mstat==0 & wave>=2008, col
    di _n "Compare B3a/B3b for 2014 with the school-attendance table for women in the GDHS 2014"
    di "final report (education chapter) and enter the published % in the response document."
}

*==============================================================================
* BLOCK 4  (yellow item 1e)  junior vs senior high school among attenders
*==============================================================================
capture noisily {
    di _n "=== B4a. Level attended, married attenders, by survey ==="
    tab hv122 wave if insamp & attend==1 & wave>=2003, col
    di _n "=== B4b. Years of education completed (hv108) by level (hv122), 2014 and 2022 ==="
    tab hv108 hv122 if insamp & attend==1 & wave==2014
    tab hv108 hv122 if insamp & attend==1 & wave==2022
    di _n "=== B4c. Approximate Ghana level from hv108 (completed years -> current grade) ==="
    * primary = grades 1-6 (completed 0-5), JHS = grades 7-9 (completed 6-8),
    * SHS = grades 10-12 (completed 9-11), post-secondary/tertiary = completed 12+
    * *** VERIFY against the education structure used in the GDHS 2022 report ***
    gen byte lvl_gh = .
    replace lvl_gh = 1 if inrange(hv108,0,5)  & attend==1
    replace lvl_gh = 2 if inrange(hv108,6,8)  & attend==1
    replace lvl_gh = 3 if inrange(hv108,9,11) & attend==1
    replace lvl_gh = 4 if inrange(hv108,12,25) & attend==1
    label define lg 1 "Primary" 2 "JHS" 3 "SHS" 4 "Post-secondary+"
    label values lvl_gh lg
    tab lvl_gh wave if insamp & attend==1 & wave>=2008, col
    tab lvl_gh hv122 if insamp & attend==1 & wave>=2008, row
    di _n "=== B4d. Weighted % of ALL married women 15-24 attending each Ghana level ==="
    forvalues L = 1/4 {
        gen byte att_gh`L' = (lvl_gh==`L') if insamp & wave>=2008
        svy, subpop(if insamp & wave>=2008): proportion att_gh`L', over(wave)
    }
}

*==============================================================================
* BLOCK 5  (yellow item 1f)  2014 vs 2022 decomposition: detailed contributions
*   The detailed numbers are already in 08_revision.log (R10c).  This block adds
*   the Oaxaca-Blinder version that is INDEPENDENT of the omitted category
*   (Yun normalisation).  oaxaca's categorical() needs each dummy set to include
*   the BASE category dummy, so those are created here.  Separator = comma.
*==============================================================================
capture noisily {
    di _n "=== B5a. Oaxaca-Blinder, 2014 vs 2022, Yun-normalised dummy sets ==="
    quietly levelsof ${WQ}, local(_wl)
    local _wf : word 1 of `_wl'
    gen byte z_coast = (zone3==1)      if !missing(zone3)
    gen byte wq_ref  = (${WQ}==`_wf')  if !missing(${WQ})
    gen byte rel_chr = (relig4==1)     if !missing(relig4)
    global FXD "age20_24 rural z_mid z_north $WQD $RELD ed_sec child early_mar cohab"
    preserve
    keep if cc & inlist(wave,2014,2022)
    gen byte grp = (wave==2022)
    capture noisily oaxaca attend $FXD [pweight=wt], by(grp) pooled swap vce(cluster psu) ///
        categorical(z_coast z_mid z_north, wq_ref $WQD, rel_chr $RELD)
    if _rc {
        di as err "categorical() failed (rc=" _rc "); check  help oaxaca  for your version."
        di as err "Fallback: report only the aggregate Oaxaca results and the education term."
    }
    restore
    di _n "=== B5b. Same for 1993-2008 vs 2014-22 ==="
    preserve
    gen byte grp = .
    foreach w of global FG0 {
        replace grp = 0 if wave==`w'
    }
    foreach w of global FG1 {
        replace grp = 1 if wave==`w'
    }
    keep if cc & !missing(grp)
    capture noisily oaxaca attend $FXD [pweight=wt], by(grp) pooled swap vce(cluster psu) ///
        categorical(z_coast z_mid z_north, wq_ref $WQD, rel_chr $RELD)
    restore
}
capture restore
* OPTIONAL: repeat the 2014-22 Fairlie decomposition with a seed so it can be replicated.
* Switch on only if you are willing to refresh Table 4 panel B with the new numbers.
local RERUN_FAIRLIE 0
if `RERUN_FAIRLIE' {
    capture noisily {
        preserve
        keep if cc & inlist(wave,2014,2022)
        gen byte grp = (wave==2022)
        fairlie attend $FXD [pweight=wt], by(grp) reps(100) ro seed(20261108)
        restore
    }
    capture restore
}

*==============================================================================
* BLOCK 6  pregnancy / youngest child model: n and events for Table A12
*==============================================================================
capture noisily {
    gen byte pregnant = (v213==1) if inlist(v213,0,1)
    gen int  ageyc_m  = v008 - b3_01 if !missing(b3_01) & !missing(v008)
    gen byte yc_grp = 0 if has_child==0
    replace  yc_grp = 1 if has_child==1 & ageyc_m<12
    replace  yc_grp = 2 if has_child==1 & inrange(ageyc_m,12,35)
    replace  yc_grp = 3 if has_child==1 & ageyc_m>=36 & !missing(ageyc_m)
    svy, subpop(if cc & !missing(pregnant,yc_grp)): logit attend i.period3 `X2' ///
        i.educ3 i.yc_grp i.pregnant i.early_mar i.cohab, or
    di "Subpopulation n   = " e(N_sub)
    count if cc & !missing(pregnant,yc_grp)
    count if cc & !missing(pregnant,yc_grp) & attend==1
    di _n "--- age and early marriage ---"
    tab early_mar agegrp if cc, col
    tab early_mar if cc & inrange(v012,15,17)
    tab early_mar if cc & inrange(v012,18,19)
}

*==============================================================================
* BLOCK 7  minimum detectable interaction ORs (fixed version of 08 block R9)
*   The old code failed because colfullnames returns "attend:1.late#..." which
*   lincom cannot parse.  _se[] with colnames avoids the equation prefix.
*   (Run 2: the loop header failed because ${WQ} inside a brace block confuses
*   Stata's brace counting; the global is now copied to a local first.)
*==============================================================================
capture noisily {
    di _n "=== B7. Minimum detectable interaction OR = exp(2.80 x SE) ==="
    local wqv "${WQ}"
    foreach m in urban agegrp zone3 `wqv' educ3 {
        quietly svy, subpop(cc): logit attend i.late##i.`m' `X3'
        di as txt "Moderator `m':"
        local cn : colnames e(b)
        foreach t of local cn {
            if strpos("`t'","1.late#")>0 & strpos("`t'","b.")==0 {
                di as txt "   `t'   SE = " %6.3f _se[`t'] "   MDE OR = " %6.2f exp(2.80*_se[`t'])
            }
        }
    }
}

di _n as txt "=== END OF Outstanding_checks.do ==="
log close LOC
