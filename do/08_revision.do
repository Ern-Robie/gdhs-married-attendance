*==============================================================================
* 08_revision.do  -  Extra analyses requested in the reviewer report
*
* Run AFTER 00_master.do, 01_build.do and 04_models.do have been run once.
* Every block is labelled with the reviewer comment it answers (MJ = major,
* MN = minor). Copy the printed numbers into the placeholders marked
* [R-xx] in the tracked-changes manuscript and in the response table.
* Each block is wrapped in -capture noisily- so one failure does not stop the rest.
* Lines marked *** VERIFY *** need checking against your own files.
*==============================================================================
version 16.0
if "$ROOT"=="" {
    di as err "Run 00_master.do first"
    exit 198
}
capture log close L08
log using "$LOG/08_revision.log", replace text name(L08)

*------------------------------------------------------------------------------
* 0. Load the pooled file and add the extra variables that were not kept in 01_build
*------------------------------------------------------------------------------
use "$OUT/gdhs_pooled.dta", clear
svyset psu [pweight=wt], strata(strata) singleunit(centered)
replace cc = 0 if missing($WQ)
do "$DO/_make_dummies.do"

* Extra raw variables, wave by wave, merged on caseid.
*   PR: hv122 (level of education currently attended), hv108 (years completed), hv109 (attainment)
*   IR: v213 (currently pregnant), b3_01 / v008 (age of the youngest child), v135 (de facto / de jure residence)
* *** VERIFY the variable names exist in every wave; the code skips missing ones. ***
tempfile extra
local first 1
foreach y of global WAVES {
    use "${RAW}/${IR_`y'}.dta", clear
    foreach v in v213 v008 b3_01 v135 v102 {
        capture confirm variable `v'
        if _rc gen double `v' = .
    }
    gen long hv001 = v001
    gen long hv002 = v002
    gen int  hvidx = v003
    keep caseid hv001 hv002 hvidx v213 v008 b3_01 v135
    tempfile irx
    save `irx', replace
    use "${RAW}/${PR_`y'}.dta", clear
    foreach v in hv122 hv108 hv109 hv110 hv121 hv103 hv104 {
        capture confirm variable `v'
        if _rc gen double `v' = .
    }
    keep if hv104==2
    keep hv001 hv002 hvidx hv122 hv108 hv109 hv110 hv103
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
merge 1:1 caseid wave using `extra', keep(master match) nogen   // *** VERIFY: caseid is unique within wave ***
svyset psu [pweight=wt], strata(strata) singleunit(centered)
replace cc = 0 if missing($WQ)
do "$DO/_make_dummies.do"
* NOTE: w2022 already exists from _make_dummies.do (1 if wave==2022, else 0)
gen byte period2 = 1 if wave<=2008
replace  period2 = 2 if wave>=2014
local X2 i.agegrp i.urban i.zone3 i.${WQ} i.relig4
local X3 `X2' i.educ3 i.has_child i.early_mar i.cohab

*------------------------------------------------------------------------------
* R1 (MJ8, MN14): weighted pooled prevalence, overall and by period; design df
*------------------------------------------------------------------------------
capture noisily {
    di _n "=== R1. Weighted pooled prevalence (v005 normalised within survey) ==="
    svy, subpop(insamp): proportion attend
    svy, subpop(insamp): proportion attend, over(period3)
    svy, subpop(insamp): proportion attend, over(period2)
    di "Design df (MJ8):"
    svy, subpop(cc): logit attend i.wave `X3'
    di "df_r = " e(df_r) "   strata = " e(N_strata) "   PSUs = " e(N_psu)
    * Check unique PSU and strata ids across waves (should print 0 problems)
    preserve
    keep if insamp
    bysort psu (wave): gen byte _bad = (wave[1]!=wave[_N])
    quietly count if _bad
    di "PSU ids shared across waves: " r(N)
    bysort strata (wave): replace _bad = (wave[1]!=wave[_N])
    quietly count if _bad
    di "Strata ids shared across waves: " r(N)
    restore
}

*------------------------------------------------------------------------------
* R2 (MJ1, MJ2): 2014 vs 2022 as the primary contrast, 2008-14-22 series,
*                all pairwise period contrasts from M3
*------------------------------------------------------------------------------
capture noisily {
    di _n "=== R2a. Primary contrast: 2022 vs 2014 (same variable, same code) ==="
    svy, subpop(if cc & inlist(wave,2014,2022)): logit attend i.w2022 `X2', or
    svy, subpop(if cc & inlist(wave,2014,2022)): logit attend i.w2022 `X3', or
    di _n "=== R2b. 2008-2014-2022 consistent series (hv121 code 2 only) ==="
    svy, subpop(if cc & wave>=2008): logit attend ib2008.wave `X3', or
    testparm i.wave
    di _n "=== R2c. All pairwise period contrasts from M3 (lincom, odds ratios) ==="
    svy, subpop(cc): logit attend ib2014.period3 `X3'
    lincom 1.period3, or     // 1993-98 vs 2014-22
    lincom 2.period3, or     // 2003-08 vs 2014-22
    svy, subpop(cc): logit attend ib2.period3 `X3'
    lincom 3.period3, or     // 2014-22 vs 2003-08  (reviewer's ~2.6)
    di _n "=== R2d. 2022 against each earlier round (M3 with survey dummies) ==="
    svy, subpop(cc): logit attend ib2022.wave `X3'
    foreach w in 1993 1998 2003 2008 2014 {
        lincom `w'.wave, or
    }
    di _n "=== R2e. 2022 vs pooled pre-2017 rounds ==="
    gen byte pre2017 = (wave<=2014) if !missing(wave)
    svy, subpop(cc): logit attend i.pre2017 `X3', or
}

*------------------------------------------------------------------------------
* R3 (MJ3): education as mediator; prior attainment net of the current school year
*------------------------------------------------------------------------------
capture noisily {
    di _n "=== R3a. Period estimates WITH and WITHOUT education (mediation framing) ==="
    svy, subpop(if cc & wave>=2008): logit attend i.w2022 `X2' i.has_child i.early_mar i.cohab, or
    svy, subpop(if cc & wave>=2008): logit attend i.w2022 `X3', or
    svy, subpop(cc): logit attend i.period3 `X2' i.has_child i.early_mar i.cohab, or
    svy, subpop(cc): logit attend i.period3 `X3', or

    di _n "=== R3b. Prior attainment net of the current year (2008-2022; hv122 not in 1993/98) ==="
    * hv122: 0 none/pre-school, 1 primary, 2 secondary, 3 higher  *** VERIFY coding per wave ***
    gen byte educ_prior = educ3
    replace educ_prior = 0 if attend==1 & hv122==1                 // now in primary -> none completed
    replace educ_prior = 1 if attend==1 & inlist(hv122,2)          // now in secondary -> primary completed
    replace educ_prior = 2 if attend==1 & hv122==3                 // now in higher -> secondary completed
    tab educ3 educ_prior if insamp & wave>=2008, missing
    svy, subpop(if cc & wave>=2008 & !missing(educ_prior)): logit attend i.w2022 `X2' i.educ_prior i.has_child i.early_mar i.cohab, or
    di "Note: separation (no attender with educ_prior==0) is likely; if so rerun with firthlogit."
    di _n "=== R3c. Restricted to women who had completed primary before this school year ==="
    svy, subpop(if cc & wave>=2008 & educ_prior>=1): logit attend i.w2022 `X2' i.has_child i.early_mar i.cohab, or
}

*------------------------------------------------------------------------------
* R4 (MJ5): never-married comparison group, same surveys, women 15-24
*------------------------------------------------------------------------------
capture noisily {
    di _n "=== R4. Union status x period ==="
    gen byte union_st = 1 if mstat==1
    replace  union_st = 0 if mstat==0
    gen byte nm_cc = ins1524 & !missing(union_st,agegrp,urban,zone3,wq_pca,relig4)
    svy, subpop(if ins1524 & !missing(union_st)): proportion attend, over(union_st wave)
    svy, subpop(if ins1524 & !missing(union_st)): proportion attend, over(union_st period2)
    * ratio and gap by wave
    svy, subpop(nm_cc): logit attend i.union_st##i.period2 i.agegrp i.urban i.zone3 i.${WQ} i.relig4, or
    margins union_st#period2, subpop(nm_cc)
    margins period2, dydx(union_st) subpop(nm_cc)          // married - never married gap, by period
    testparm i.union_st#i.period2
    * the 2008-22 series only
    svy, subpop(if nm_cc & wave>=2008): logit attend i.union_st##i.w2022 i.agegrp i.urban i.zone3 i.${WQ} i.relig4, or
    margins union_st#w2022, subpop(if nm_cc & wave>=2008)
}

*------------------------------------------------------------------------------
* R5 (MJ6, MN9): level of school attended (hv122), timing, boarding/coverage proxy
*------------------------------------------------------------------------------
capture noisily {
    di _n "=== R5a. Level currently attended among attenders (2008-2022) ==="
    tab hv122 wave if insamp & attend==1, col
    svy, subpop(if insamp & attend==1 & wave>=2008): tab hv122 period2, col count
    tab hv122 agegrp if insamp & attend==1, col
    di _n "=== R5b. Attendance by level, 2014 vs 2022 (weighted % of all married 15-24) ==="
    foreach L in 1 2 3 {
        gen byte att_L`L' = (attend==1 & hv122==`L') if insamp & wave>=2008
        svy, subpop(if insamp & wave>=2008): proportion att_L`L', over(wave)
    }
    di _n "=== R5c. Interview month by wave (fieldwork timing, MN9) ==="
    tab int_month wave if insamp
    di _n "=== R5d. De facto residents vs visitors among the analytic sample (MN11) ==="
    tab hv103 wave if insamp, col
}

*------------------------------------------------------------------------------
* R6 (MJ7, MN7): childbearing in more detail: current pregnancy, age of youngest child
*------------------------------------------------------------------------------
capture noisily {
    di _n "=== R6. Pregnancy and age of youngest child (M3 without 'has a child') ==="
    gen byte pregnant = (v213==1) if inlist(v213,0,1)
    gen int  ageyc_m  = v008 - b3_01 if !missing(b3_01) & !missing(v008)
    gen byte yc_grp = 0 if has_child==0
    replace  yc_grp = 1 if has_child==1 & ageyc_m<12
    replace  yc_grp = 2 if has_child==1 & inrange(ageyc_m,12,35)
    replace  yc_grp = 3 if has_child==1 & ageyc_m>=36 & !missing(ageyc_m)
    tab yc_grp wave if insamp, col
    svy, subpop(if cc & !missing(pregnant,yc_grp)): logit attend i.period3 `X2' i.educ3 i.yc_grp i.pregnant i.early_mar i.cohab, or
    * collinearity of age and early marriage (MJ7 last bullet)
    tab early_mar agegrp if cc, col
    tab early_mar if cc & inrange(v012,15,17)
    tab early_mar if cc & inrange(v012,18,19)
}

*------------------------------------------------------------------------------
* R7 (MJ9): bounds on the invalid code 9 for 2003 and 2008
*------------------------------------------------------------------------------
capture noisily {
    di _n "=== R7. Bounds analysis (hv121 == 9, 2003 and 2008) ==="
    gen byte att_lo = attend
    gen byte att_hi = attend
    replace att_lo = 0 if hv121_raw==9 & tgt
    replace att_hi = 1 if hv121_raw==9 & tgt
    di "Lower bound (all code-9 women NOT attending):"
    svy, subpop(if tgt & inlist(wave,2003,2008)): proportion att_lo, over(wave)
    di "Upper bound (all code-9 women attending):"
    svy, subpop(if tgt & inlist(wave,2003,2008)): proportion att_hi, over(wave)
    di "Unweighted counts:"
    tab wave hv121_raw if tgt & inlist(wave,2003,2008), missing
}

*------------------------------------------------------------------------------
* R8 (MJ8): de-normalised weights. EDIT the national female 15-49 populations
*------------------------------------------------------------------------------
capture noisily {
    di _n "=== R8. Population-scaled weights ==="
    * Fill in the number of women aged 15-49 in Ghana at each survey's mid-year
    * (UN World Population Prospects or census-based projections; cite the source).
    * Leave as missing (.) until you have the figures; the block then stops.
    local P1993 = .
    local P1998 = .
    local P2003 = .
    local P2008 = .
    local P2014 = .
    local P2022 = .
    gen double wt_pop = .
    foreach y of global WAVES {
        quietly summarize wt if wave==`y'
        replace wt_pop = wt * (`P`y'' / r(sum)) if wave==`y'
    }
    quietly count if missing(wt_pop)
    if r(N)>0 {
        di as err "Fill in P1993..P2022 above before using wt_pop."
    }
    else {
        svyset psu [pweight=wt_pop], strata(strata) singleunit(centered)
        svy, subpop(insamp): proportion attend, over(period3)
        svy, subpop(insamp): proportion attend, over(period2)
        svy, subpop(cc): logit attend i.period3 `X3', or
        svyset psu [pweight=wt], strata(strata) singleunit(centered)
    }
}

*------------------------------------------------------------------------------
* R9 (MJ11): minimum detectable interaction ORs; Firth vs survey comparison
*------------------------------------------------------------------------------
capture noisily {
    di _n "=== R9. Minimum detectable interaction OR (80% power, alpha 0.05 = exp(2.80*SE)) ==="
    foreach m in urban agegrp zone3 wq3 {
        quietly svy, subpop(cc): logit attend i.late##i.`m' `X3'
        di as txt "Moderator `m':"
        matrix b = e(b)
        local cn : colfullnames e(b)
        foreach t of local cn {
            if strpos("`t'","1.late#") {
                quietly lincom `t'
                di as txt "   `t'  SE = " %6.3f r(se) "   MDE OR = " %6.2f exp(2.80*r(se))
            }
        }
    }
    * Stratified prevalence with CI for a descriptive H4
    foreach m in urban zone3 educ3 wq3 agegrp {
        svy, subpop(insamp): proportion attend, over(`m' period2)
    }
}

*------------------------------------------------------------------------------
* R10 (MJ11): Fairlie with random ordering; Oaxaca with Yun normalisation
*------------------------------------------------------------------------------
capture noisily {
    di _n "=== R10a. Fairlie, random ordering of covariates (ro) ==="
    preserve
    gen byte grp = .
    foreach w of global FG0 {
        replace grp = 0 if wave==`w'
    }
    foreach w of global FG1 {
        replace grp = 1 if wave==`w'
    }
    global FXD "age20_24 rural z_mid z_north $WQD $RELD ed_sec child early_mar cohab"
    keep if cc & !missing(grp)
    capture noisily fairlie attend $FXD [pweight=wt], by(grp) reps(100) ro
    if _rc {
        di as err "fairlie, ro failed (rc=" _rc "). Try:  fairlie attend $FXD [pweight=wt], by(grp) reps(100) ro seed(20261108)"
    }
    di _n "=== R10b. Oaxaca-Blinder with Yun (2005) normalisation of the dummy sets ==="
    * *** VERIFY syntax with  help oaxaca : normalize() takes name = varlist pairs ***
    capture noisily oaxaca attend $FXD [pweight=wt], by(grp) pooled swap vce(cluster psu) ///
        normalize(zone: z_mid z_north \ assets: $WQD \ religion: $RELD)
    if _rc {
        di as err "normalize() failed (rc=" _rc "). Alternative: categorical(z_mid z_north \ wqd2 wqd3 \ rel_mus rel_trad)"
        capture noisily oaxaca attend $FXD [pweight=wt], by(grp) pooled swap vce(cluster psu) ///
            categorical(z_mid z_north \ wqd2 wqd3 \ rel_mus rel_trad)
    }
    restore
}

*------------------------------------------------------------------------------
* R10c (MJ1): decomposition restricted to 2014 vs 2022 (same variable, same code)
*------------------------------------------------------------------------------
capture noisily {
    di _n "=== R10c. Fairlie and Oaxaca, 2014 (group 0) vs 2022 (group 1) ==="
    preserve
    keep if cc & inlist(wave,2014,2022)
    gen byte grp = (wave==2022)
    global FXD "age20_24 rural z_mid z_north $WQD $RELD ed_sec child early_mar cohab"
    capture noisily fairlie attend $FXD [pweight=wt], by(grp) reps(100) ro
    if _rc di as err "fairlie failed (only 18 attenders in 2014): report as not estimable if so."
    capture noisily oaxaca attend $FXD [pweight=wt], by(grp) pooled swap vce(cluster psu)
    restore
}

*------------------------------------------------------------------------------
* R11 (MJ1): how never-attenders were coded in 1993/98 (hv110) and missing values
*------------------------------------------------------------------------------
capture noisily {
    di _n "=== R11. hv110 / hv121 by education in 1993-98 ==="
    tab hv121_raw educ3 if tgt & wave<=1998, missing col
    tab hv110 educ3 if tgt & wave<=1998, missing col
    tab hv121_raw educ3 if tgt & wave>=2003, missing col
    * Note: in 1993/98 the PR file reports hv110 only for members who ever attended school;
    * check the manual for the skip pattern  *** VERIFY in the DHS-III / DHS-IV recode manuals ***
}

*------------------------------------------------------------------------------
* R12 (MJ11): Firth with a weighted-penalised alternative check (replicate bootstrap)
*------------------------------------------------------------------------------
capture noisily {
    di _n "=== R12. Weighted logit with Firth-type penalty via bootstrap of PSUs (illustrative) ==="
    * firthlogit does not accept pweights; the simplest defensible option is to report the
    * survey-weighted ORs as primary and Firth as a small-sample check, as the revised text says.
    * To go further, use  -firthlogit-  with a cluster bootstrap:
    *   bootstrap, cluster(psu) strata(strata) reps(500) seed(20261108): firthlogit attend ...
    * (unweighted) and compare with the survey-weighted M3 coefficient.
    di "See text of Section 3.5 in the revised manuscript."
}

log close L08
